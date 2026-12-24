package app.etios.central;

import android.app.Notification;
import android.app.PendingIntent;
import android.app.Service;
import android.bluetooth.BluetoothAdapter;
import android.bluetooth.BluetoothDevice;
import android.bluetooth.BluetoothSocket;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.location.Location;
import android.location.LocationListener;
import android.location.LocationManager;
import android.os.Build;
import android.os.Bundle;
import android.os.IBinder;
import android.os.PowerManager;

import java.io.BufferedReader;
import java.io.File;
import java.io.FileReader;
import java.io.FileWriter;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.io.OutputStream;
import java.lang.reflect.Method;
import java.net.HttpURLConnection;
import java.net.URL;
import java.net.URLEncoder;
import java.util.ArrayDeque;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.UUID;

/**
 * Serviço em primeiro plano: conecta no ELM327 pelo Bluetooth, lê o OBD, junta o GPS da central e envia ao
 * receptor do homelab no mesmo formato do Torque. Reconecta sozinho para sempre; nunca para por erro.
 */
public class ObdService extends Service {
    static final UUID SPP = UUID.fromString("00001101-0000-1000-8000-00805F9B34FB");
    static final int FILA_MAX = 5000;

    // Estado lido pela tela principal.
    static volatile String status = "parado";
    static volatile String adaptador = "";
    static volatile long ultimaLeitura = 0, enviadas = 0;
    static volatile int fila = 0;
    static volatile boolean obdOk = false;
    // Indicadores para a tela: último envio aceito pelo homelab, último fix do GPS e satélites em uso.
    static volatile long ultimoEnvioOk = 0, ultimoGps = 0;
    static volatile int satelites = 0, satelitesVistos = 0;
    static volatile float precisaoGps = 0;

    // Códigos de falha: o painel pede, o laço do OBD atende entre duas leituras.
    static volatile boolean pedeDtc = false, pedeApagar = false;
    static volatile String dtcJson = "{\"lido\":0}";

    // 0.22: direção. O painel diz quem dirige e se a coleta está ligada; o resumo sai no fim da viagem pela fila do envio.
    static volatile String dirPerfil = "", dirNome = "";
    static volatile boolean dirColeta = true;
    volatile Direcao dir;
    long dirSalvo = 0;

    /** Instância viva, para o painel ler GPS e OBD direto (sem internet). */
    static volatile ObdService eu;

    /** A leitura atual no mesmo formato de /ultima do homelab: {total, recebido, sessao, dados}. */
    String leituraJson() {
        long agora = System.currentTimeMillis();
        boolean comObd = obdOk && agora - ultimaLeitura < 10000;
        Location l = gps;
        boolean comGps = l != null && agora - l.getTime() < 15000;
        if (!comObd && !comGps) return "{\"total\":0}";
        StringBuilder d = new StringBuilder();
        if (comObd) synchronized (atual) {
            js(d, "kc", atual.get("0C")); js(d, "kd", atual.get("0D")); js(d, "k5", atual.get("05"));
            js(d, "k2f", atual.get("2F")); js(d, "k52", atual.get("52")); js(d, "k10", atual.get("10"));
            js(d, "k4", atual.get("04")); js(d, "k42", atual.get("42")); js(d, "kff1238", atual.get("42"));
            if (atual.containsKey("10")) js(d, "kff1271", litros);
            for (String p : EXTRAS) js(d, "k" + Integer.toHexString(Integer.parseInt(p, 16)), atual.get(p));
        }
        if (comGps) {
            js(d, "kff1006", l.getLatitude()); js(d, "kff1005", l.getLongitude());
            if (l.hasSpeed()) js(d, "kff1001", l.getSpeed() * 3.6);
            if (l.hasBearing() && l.hasSpeed() && l.getSpeed() > 1.5f) js(d, "kff1007", (double) l.getBearing());
            if (l.hasAccuracy()) js(d, "kff1239", (double) l.getAccuracy());
            if (l.hasAltitude()) js(d, "kff1010", l.getAltitude());
        }
        long t = Math.max(comObd ? ultimaLeitura : 0, comGps ? ultimoGps : 0);
        return "{\"total\":1,\"local\":true,\"recebido\":" + String.format(Locale.US, "%.3f", t / 1000.0)
                + ",\"sessao\":\"" + sessao + "\",\"dados\":{" + d + "}}";
    }

    static void js(StringBuilder d, String k, Double v) {
        if (v == null || v.isNaN() || v.isInfinite()) return;
        if (d.length() > 0) d.append(',');
        d.append('"').append(k).append("\":\"").append(String.format(Locale.US, "%.6f", v)).append('"');
    }

    private volatile boolean rodando;
    private final Map<String, Double> atual = new LinkedHashMap<String, Double>();
    private final ArrayDeque<String> pendentes = new ArrayDeque<String>();
    private final Set<String> semSuporte = new HashSet<String>();
    private volatile Location gps;
    private String sessao;
    private double litros = 0;
    private long ultimoMaf = 0;
    private PowerManager.WakeLock wl;
    private LocationManager lm;

    private final LocationListener ouvinte = new LocationListener() {
        public void onLocationChanged(Location l) { gps = l; ultimoGps = System.currentTimeMillis(); precisaoGps = l.hasAccuracy() ? l.getAccuracy() : 0; }
        public void onStatusChanged(String p, int s, Bundle b) {}
        public void onProviderEnabled(String p) {}
        public void onProviderDisabled(String p) {}
    };

    @SuppressWarnings("deprecation")
    private final android.location.GpsStatus.Listener satOuvinte = new android.location.GpsStatus.Listener() {
        public void onGpsStatusChanged(int ev) {
            try {
                android.location.GpsStatus st = lm.getGpsStatus(null);
                int usados = 0, vistos = 0;
                for (android.location.GpsSatellite sat : st.getSatellites()) { vistos++; if (sat.usedInFix()) usados++; }
                satelites = usados; satelitesVistos = vistos;
            } catch (Exception e) { /* sem permissão ou sem GPS */ }
        }
    };

    static SharedPreferences prefs(Context c) { return c.getSharedPreferences("carro", MODE_PRIVATE); }

    @Override
    public IBinder onBind(Intent i) { return null; }

    @Override
    public void onCreate() {
        super.onCreate();
        eu = this;
        Intent abrir = new Intent(this, MainActivity.class);
        PendingIntent pi = PendingIntent.getActivity(this, 0, abrir, 0);
        Notification n = new Notification.Builder(this)
                .setContentTitle("Bino conectado ao homelab")
                .setContentText("Lendo o OBD e enviando ao painel")
                .setSmallIcon(android.R.drawable.stat_sys_data_bluetooth)
                .setContentIntent(pi).setOngoing(true).build();
        startForeground(1, n);
        PowerManager pm = (PowerManager) getSystemService(POWER_SERVICE);
        wl = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "carro:obd");
        wl.acquire();
        carregaFila();
        SharedPreferences dp = prefs(this);
        dirPerfil = dp.getString("dir_perfil", ""); dirNome = dp.getString("dir_nome", ""); dirColeta = dp.getBoolean("dir_coleta", true);
        carregaDirecao();
        ligaGps();
        rodando = true;
        sessao = String.valueOf(System.currentTimeMillis());
        dir = new Direcao(sessao);
        new Thread(new Runnable() { public void run() { laçoObd(); } }, "obd").start();
        new Thread(new Runnable() { public void run() { laçoEnvio(); } }, "envio").start();
    }

    @Override
    public int onStartCommand(Intent i, int f, int id) { return START_STICKY; }

    @Override
    public void onDestroy() {
        if (eu == this) eu = null;
        rodando = false;
        salvaDirecaoParcial();
        salvaFila();
        try { lm.removeUpdates(ouvinte); lm.removeGpsStatusListener(satOuvinte); } catch (Exception e) { /* sem GPS */ }
        if (wl != null && wl.isHeld()) wl.release();
        status = "parado";
        super.onDestroy();
    }

    void ligaGps() {
        try {
            if (Build.VERSION.SDK_INT >= 23 && checkSelfPermission(android.Manifest.permission.ACCESS_FINE_LOCATION) != PackageManager.PERMISSION_GRANTED) return;
            lm = (LocationManager) getSystemService(LOCATION_SERVICE);
            lm.requestLocationUpdates(LocationManager.GPS_PROVIDER, 2000, 0, ouvinte);
            lm.addGpsStatusListener(satOuvinte);
        } catch (Exception e) { /* central sem GPS: segue só com o OBD */ }
    }

    static void dorme(long ms) { try { Thread.sleep(ms); } catch (InterruptedException e) { /* segue */ } }

    // ---------------- OBD ----------------

    void laçoObd() {
        while (rodando) {
            if (prefs(this).getBoolean("simulado", false)) { simula(); continue; }
            BluetoothSocket s = null;
            try {
                BluetoothDevice d = escolheAdaptador();
                if (d == null) { status = "nenhum adaptador OBD pareado"; dorme(3000); continue; }
                adaptador = d.getName() + " (" + d.getAddress() + ")";
                status = "conectando em " + d.getName();
                s = conecta(d);
                InputStream in = s.getInputStream();
                OutputStream out = s.getOutputStream();
                inicia(in, out);
                // Ficou fora do ar por mais de 5 min (carro desligado, adaptador sumiu): começa uma sessão nova.
                if (desconectouEm > 0 && System.currentTimeMillis() - desconectouEm > 300000) novaSessao();
                desconectouEm = 0;
                obdOk = true;
                status = "OBD conectado";
                semSuporte.clear();
                falhas.clear();
                Congelado cg = new Congelado();
                int ciclo = 0;
                pedeDtc = true; // a cada conexão, confere a luz de injeção uma vez
                leSuportados(in, out);
                while (rodando && !prefs(this).getBoolean("simulado", false)) {
                    if (pedeApagar) { pedeApagar = false; apagaDtc(in, out); pedeDtc = true; }
                    if (pedeDtc) { pedeDtc = false; leDtc(in, out); }
                    String r0c = le(in, out, "0C"), r0d = le(in, out, "0D"); le(in, out, "10");
                    String motivo = cg.confere(r0c + "|" + r0d, num("0C"), num("0D"), velGps(), System.currentTimeMillis());
                    if (motivo != null) throw new Exception(motivo);
                    alimentaDirecao();
                    if (ciclo % 2 == 1 && suportados.contains("11")) le(in, out, "11");
                    if (ciclo % 5 == 0) {
                        for (int x = 0; x < 2 && !suportados.isEmpty(); x++) {
                            String p = EXTRAS[rodizio++ % EXTRAS.length];
                            if (suportados.contains(p) && !p.equals("11")) le(in, out, p);
                        }
                        le(in, out, "05"); le(in, out, "2F"); le(in, out, "52"); le(in, out, "04"); le(in, out, "42");
                        if (semSuporte.contains("42")) {
                            Double v = Elm.tensaoAtrv(cmd(in, out, "ATRV", 2000));
                            if (v != null) põe("42", v);
                        }
                    }
                    ciclo++;
                }
            } catch (Exception e) {
                status = "OBD desconectado: " + e.getMessage();
            } finally {
                obdOk = false;
                if (desconectouEm == 0) desconectouEm = System.currentTimeMillis();
                // Não reaproveita valores do OBD de antes da queda: até reconectar, só vai o GPS.
                synchronized (atual) { atual.clear(); ultimoMaf = 0; }
                try { if (s != null) s.close(); } catch (Exception e) { /* já fechado */ }
            }
            dorme(3000);
        }
    }

    BluetoothDevice escolheAdaptador() {
        BluetoothAdapter ba = BluetoothAdapter.getDefaultAdapter();
        if (ba == null) return null;
        if (!ba.isEnabled()) { ba.enable(); dorme(3000); }
        String mac = prefs(this).getString("mac", "");
        BluetoothDevice palpite = null;
        for (BluetoothDevice d : ba.getBondedDevices()) {
            if (d.getAddress().equals(mac)) return d;
            String n = d.getName() == null ? "" : d.getName().toUpperCase(Locale.ROOT);
            if (palpite == null && (n.contains("OBD") || n.contains("V-LINK") || n.contains("VLINK") || n.contains("ELM") || n.contains("NONAME"))) palpite = d;
        }
        return palpite;
    }

    BluetoothSocket conecta(BluetoothDevice d) throws Exception {
        BluetoothAdapter.getDefaultAdapter().cancelDiscovery();
        BluetoothSocket s = null;
        try {
            s = d.createRfcommSocketToServiceRecord(SPP);
            s.connect();
            return s;
        } catch (Exception e) {
            try { if (s != null) s.close(); } catch (Exception ignore) { /* nada */ }
            // Alguns adaptadores chineses só aceitam o canal 1 direto.
            Method m = d.getClass().getMethod("createRfcommSocket", int.class);
            s = (BluetoothSocket) m.invoke(d, 1);
            s.connect();
            return s;
        }
    }

    /** 0.19: PIDs extras lidos em rodízio, só se o carro declarar suporte (bitmaps 0100/0120/0140/0160). */
    static final String[] EXTRAS = {"0F","11","0B","06","07","0E","46","33","1F","21","31","14","15"};
    final java.util.Set<String> suportados = new java.util.HashSet<String>();
    int rodizio = 0;
    void leSuportados(InputStream in, OutputStream out) {
        suportados.clear();
        StringBuilder lista = new StringBuilder();
        String[] bases = {"00", "20", "40", "60"};
        for (int k = 0; k < bases.length; k++) {
            try {
                int[] b = Elm.bytes(cmd(in, out, "01" + bases[k], 3000), bases[k]);
                if (b == null || b.length < 4) break;
                int base = Integer.parseInt(bases[k], 16);
                for (int i = 0; i < 32; i++) if ((b[i / 8] & (0x80 >> (i % 8))) != 0) {
                    String p = String.format("%02X", base + i + 1); suportados.add(p); lista.append(p).append(' ');
                }
                if ((b[3] & 1) == 0) break;
            } catch (Exception e) { break; }
        }
        try { PainelActivity.audGlobal("obd: carro declara " + suportados.size() + " PIDs: " + lista.toString().trim()); } catch (Exception ignorado) { }
    }

    void inicia(InputStream in, OutputStream out) throws Exception {
        cmd(in, out, "ATZ", 5000);
        dorme(500);
        for (String c : new String[]{"ATE0", "ATL0", "ATS0", "ATH0", "ATAT1"}) cmd(in, out, c, 2000);
        cmd(in, out, "ATSP6", 2000);   // Etios 2018: CAN 11 bits 500 kbps
        if (Elm.erro(Elm.limpa(cmd(in, out, "0100", 5000)))) {
            cmd(in, out, "ATSP0", 2000); // automático
            if (Elm.erro(Elm.limpa(cmd(in, out, "0100", 15000)))) throw new Exception("o carro não respondeu (ignição ligada?)");
        }
    }

    String cmd(InputStream in, OutputStream out, String c, long timeout) throws Exception {
        while (in.available() > 0) in.read();
        out.write((c + "\r").getBytes("US-ASCII"));
        out.flush();
        StringBuilder sb = new StringBuilder();
        long fim = System.currentTimeMillis() + timeout;
        while (System.currentTimeMillis() < fim) {
            if (in.available() > 0) {
                int b = in.read();
                if (b < 0) throw new Exception("conexão caiu");
                if (b == '>') return sb.toString();
                sb.append((char) b);
            } else {
                dorme(10);
            }
        }
        throw new Exception("sem resposta a " + c);
    }

    String le(InputStream in, OutputStream out, String pid) throws Exception {
        if (semSuporte.contains(pid)) return "";
        String bruto = cmd(in, out, "01" + pid, 2000);
        Double v = Elm.valor(pid, bruto);
        if (v == null) {
            Integer f = falhas.get(pid);
            f = f == null ? 1 : f + 1;
            falhas.put(pid, f);
            if (f >= 3 && !pid.equals("0C") && !pid.equals("0D")) semSuporte.add(pid);
            // RPM e velocidade sempre existem no Etios: 6 falhas seguidas = adaptador mudo, reconecta.
            if (f >= 6 && (pid.equals("0C") || pid.equals("0D"))) throw new Exception("adaptador sem dados do carro");
            return bruto;
        }
        falhas.remove(pid);
        põe(pid, v);
        return bruto;
    }

    void leDtc(InputStream in, OutputStream out) {
        try {
            int[] mil = Elm.mil(cmd(in, out, "0101", 3000));
            java.util.List<String> gravados = Elm.dtcs(cmd(in, out, "03", 5000), "43");
            java.util.List<String> pendentes = Elm.dtcs(cmd(in, out, "07", 5000), "47");
            dtcJson = "{\"lido\":" + System.currentTimeMillis() / 1000 + ",\"luz\":" + (mil == null ? "null" : mil[0] == 1 ? "true" : "false")
                    + ",\"gravados\":" + lista(gravados) + ",\"pendentes\":" + lista(pendentes) + "}";
        } catch (Exception e) {
            dtcJson = "{\"lido\":0,\"erro\":\"" + String.valueOf(e.getMessage()).replace("\"", "'") + "\"}";
        }
    }

    /** Modo 04: apaga os códigos e a luz de injeção. Só a pedido explícito do painel (com confirmação na tela). */
    void apagaDtc(InputStream in, OutputStream out) {
        try { cmd(in, out, "04", 8000); } catch (Exception e) { /* lê de novo em seguida e mostra o que ficou */ }
    }

    static String lista(java.util.List<String> l) {
        StringBuilder b = new StringBuilder("[");
        for (int i = 0; i < l.size(); i++) b.append(i > 0 ? "," : "").append('"').append(l.get(i)).append('"');
        return b.append(']').toString();
    }

    long desconectouEm = 0;

    void novaSessao() { fechaDirecao(); sessao = String.valueOf(System.currentTimeMillis()); synchronized (atual) { litros = 0; } dir = new Direcao(sessao); }

    /** Uma leitura de velocidade para o resumo da direção (só com o OBD de verdade, nunca no modo simulado). */
    void alimentaDirecao() {
        Direcao d = dir;
        if (d == null) return;
        long agora = System.currentTimeMillis();
        Location l = gps;
        boolean g = l != null && agora - l.getTime() < 5000;
        double lt; synchronized (atual) { lt = litros; }
        d.amostra(agora, num("0D"), num("0C"), g ? l.getLatitude() : null, g ? l.getLongitude() : null, dirPerfil, dirNome, dirColeta, lt);
        if (agora - dirSalvo > 30000) { dirSalvo = agora; salvaDirecaoParcial(); }
    }

    File arqDirecao() { return new File(getFilesDir(), "direcao-pendente.json"); }

    /** Guarda o resumo parcial: se a central desligar no meio, ele vai na próxima vez que o app abrir. */
    void salvaDirecaoParcial() {
        try {
            Direcao d = dir;
            String j = d == null ? null : d.json();
            File f = arqDirecao();
            if (j == null) { f.delete(); return; }
            FileWriter w = new FileWriter(f); w.write(j); w.close();
        } catch (Exception e) { /* tenta de novo depois */ }
    }

    void enfileiraDirecao(String j) {
        try {
            String q = "dir=" + URLEncoder.encode(j, "UTF-8");
            synchronized (pendentes) { pendentes.addLast(q); fila = pendentes.size(); }
        } catch (Exception e) { /* descarta */ }
    }

    void fechaDirecao() {
        Direcao d = dir;
        String j = d == null ? null : d.json();
        if (j != null) enfileiraDirecao(j);
        arqDirecao().delete();
    }

    void carregaDirecao() {
        try {
            File f = arqDirecao();
            if (!f.exists()) return;
            BufferedReader r = new BufferedReader(new FileReader(f));
            String j = r.readLine();
            r.close();
            if (j != null && j.startsWith("{")) enfileiraDirecao(j);
            f.delete();
        } catch (Exception e) { /* perdido, segue */ }
    }

    Double num(String pid) { synchronized (atual) { return atual.get(pid); } }

    Double velGps() {
        Location l = gps;
        if (l == null || !l.hasSpeed() || System.currentTimeMillis() - l.getTime() > 15000) return null;
        return l.getSpeed() * 3.6;
    }

    private final Map<String, Integer> falhas = new LinkedHashMap<String, Integer>();

    void põe(String pid, double v) {
        synchronized (atual) {
            atual.put(pid, v);
            if (pid.equals("10")) {
                long agora = System.currentTimeMillis();
                if (ultimoMaf > 0 && agora - ultimoMaf < 10000) {
                    Double et = atual.get("52");
                    litros += Elm.litrosPorSegundo(v, et == null ? 0 : et) * (agora - ultimoMaf) / 1000.0;
                }
                ultimoMaf = agora;
            }
        }
        ultimaLeitura = System.currentTimeMillis();
    }

    boolean simApagado = false;

    /** Modo de teste em casa: gera leituras plausíveis sem adaptador. */
    void simula() {
        obdOk = true;
        status = "OBD simulado";
        adaptador = "simulado";
        double t = System.currentTimeMillis() / 1000.0;
        double vel = Math.max(0, 40 + 25 * Math.sin(t / 20));
        põe("0C", 800 + vel * 35); põe("0D", vel); põe("05", 90); põe("2F", 62); põe("52", 45);
        põe("04", 30 + vel / 3); põe("42", 13.9); põe("10", 2 + vel / 8);
        if (pedeApagar) { pedeApagar = false; pedeDtc = true; simApagado = true; }
        if (pedeDtc) { pedeDtc = false; dtcJson = simApagado ? "{\"lido\":" + System.currentTimeMillis() / 1000 + ",\"luz\":false,\"gravados\":[],\"pendentes\":[]}"
                : "{\"lido\":" + System.currentTimeMillis() / 1000 + ",\"luz\":true,\"gravados\":[\"P0133\"],\"pendentes\":[\"P0171\"]}"; }
        dorme(1000);
        if (!prefs(this).getBoolean("simulado", false)) obdOk = false;
    }

    // ---------------- envio ----------------

    void laçoEnvio() {
        long ultimoSalvo = System.currentTimeMillis();
        while (rodando) {
            dorme(3000);
            String q = leitura();
            if (q != null) synchronized (pendentes) {
                pendentes.addLast(q);
                while (pendentes.size() > FILA_MAX) pendentes.removeFirst();
            }
            envia();
            if (System.currentTimeMillis() - ultimoSalvo > 30000) { salvaFila(); ultimoSalvo = System.currentTimeMillis(); }
        }
    }

    /** Monta a leitura no formato do Torque (mesmos nomes de campo que o painel v3 entende). */
    String leitura() {
        boolean comObd = obdOk && System.currentTimeMillis() - ultimaLeitura < 10000;
        Location lg = gps;
        boolean comGps = lg != null && System.currentTimeMillis() - lg.getTime() < 15000;
        if (!comObd && !comGps) return null;
        StringBuilder q = new StringBuilder();
        try {
            q.append("session=").append(sessao).append("&time=").append(System.currentTimeMillis()).append("&eml=app");
            if (!comObd) q.append("&obd=0");
            if (comObd) synchronized (atual) {
                ad(q, "kc", atual.get("0C")); ad(q, "kd", atual.get("0D")); ad(q, "k5", atual.get("05"));
                ad(q, "k2f", atual.get("2F")); ad(q, "k52", atual.get("52")); ad(q, "k10", atual.get("10"));
                ad(q, "k4", atual.get("04")); ad(q, "k42", atual.get("42")); ad(q, "kff1238", atual.get("42"));
                if (atual.containsKey("10")) ad(q, "kff1271", litros);
                for (String p : EXTRAS) ad(q, "k" + Integer.toHexString(Integer.parseInt(p, 16)), atual.get(p));
            }
            Location l = gps;
            if (l != null && System.currentTimeMillis() - l.getTime() < 15000) {
                ad(q, "kff1006", l.getLatitude()); ad(q, "kff1005", l.getLongitude());
                if (l.hasSpeed()) ad(q, "kff1001", l.getSpeed() * 3.6);
                if (l.hasBearing() && l.hasSpeed() && l.getSpeed() > 1.5f) ad(q, "kff1007", (double) l.getBearing());
                if (l.hasAccuracy()) ad(q, "kff1239", (double) l.getAccuracy());
                if (l.hasAltitude()) ad(q, "kff1010", l.getAltitude());
            }
        } catch (Exception e) {
            return null;
        }
        return q.toString();
    }

    static void ad(StringBuilder q, String k, Double v) throws Exception {
        if (v == null || v.isNaN()) return;
        q.append('&').append(k).append('=').append(URLEncoder.encode(String.format(Locale.US, "%.6f", v), "UTF-8"));
    }

    long ultimoWifi = 0;

    void ligaWifiSePreciso() {
        if (System.currentTimeMillis() - ultimoWifi < 60000) return;
        ultimoWifi = System.currentTimeMillis();
        try {
            android.net.wifi.WifiManager w = (android.net.wifi.WifiManager) getApplicationContext().getSystemService(WIFI_SERVICE);
            if (w != null && !w.isWifiEnabled()) w.setWifiEnabled(true);
            else if (w != null) w.startScan(); // procura de novo as redes salvas (ex.: hotspot do celular)
        } catch (Exception e) { /* sem permissão: segue */ }
    }

    void envia() {
        if (System.currentTimeMillis() - ultimoEnvioOk > 20000) ligaWifiSePreciso();
        String base = prefs(this).getString("url", "").trim();
        if (base.length() == 0) { fila = pendentes.size(); return; }
        while (rodando) {
            String q;
            synchronized (pendentes) { q = pendentes.peekFirst(); fila = pendentes.size(); }
            if (q == null) return;
            if (!get(base + (base.contains("?") ? "&" : "?") + q)) return; // sem internet: tenta no próximo ciclo
            synchronized (pendentes) { pendentes.pollFirst(); fila = pendentes.size(); }
            enviadas++;
            ultimoEnvioOk = System.currentTimeMillis();
        }
    }

    static boolean get(String url) {
        HttpURLConnection c = null;
        try {
            c = (HttpURLConnection) new URL(url).openConnection();
            c.setConnectTimeout(5000);
            c.setReadTimeout(5000);
            if (c.getResponseCode() != 200) return false;
            BufferedReader r = new BufferedReader(new InputStreamReader(c.getInputStream(), "UTF-8"));
            String linha = r.readLine();
            while (r.read() >= 0) { /* lê até o fim para a conexão poder ser reaproveitada */ }
            r.close();
            return linha != null && linha.startsWith("OK!");
        } catch (Exception e) {
            if (c != null) c.disconnect();
            return false;
        }
    }

    // A fila sobrevive a reinícios da central.
    void salvaFila() {
        try {
            File f = new File(getFilesDir(), "fila.txt");
            FileWriter w = new FileWriter(f);
            synchronized (pendentes) { for (String q : pendentes) w.write(q + "\n"); }
            w.close();
        } catch (Exception e) { /* tenta de novo depois */ }
    }

    void carregaFila() {
        try {
            File f = new File(getFilesDir(), "fila.txt");
            if (!f.exists()) return;
            BufferedReader r = new BufferedReader(new FileReader(f));
            String l;
            while ((l = r.readLine()) != null) if (l.length() > 0) pendentes.addLast(l);
            r.close();
            fila = pendentes.size();
        } catch (Exception e) { /* fila perdida, segue */ }
    }
}
