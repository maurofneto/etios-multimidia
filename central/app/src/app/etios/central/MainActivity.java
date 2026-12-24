package app.etios.central;

import android.app.Activity;
import android.app.AlertDialog;
import android.bluetooth.BluetoothAdapter;
import android.bluetooth.BluetoothDevice;
import android.content.DialogInterface;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.text.InputType;
import android.view.Gravity;
import android.view.View;
import android.view.inputmethod.EditorInfo;
import android.view.inputmethod.InputMethodManager;
import android.widget.Button;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.Switch;
import android.widget.TextView;

import java.net.HttpURLConnection;
import java.net.URL;
import java.util.ArrayList;
import java.util.List;

/**
 * 0.23: tela de conexão redesenhada (visual da proposta "Séria"): tudo centralizado num cartão.
 * Sem servidor: um campo só e o botão Conectar, que testa o endereço antes de salvar.
 * Com servidor: estado da leitura, Abrir painel e os ajustes do aparelho.
 * A interface continua montada em código (sem XML).
 */
public class MainActivity extends Activity {
    static final int FUNDO = Color.rgb(11, 11, 12), CARTAO = Color.rgb(28, 28, 30), CAMPO = Color.rgb(44, 44, 46),
            TINTA = Color.rgb(245, 245, 247), MUDO = Color.rgb(161, 161, 166), AZUL = Color.rgb(10, 111, 224),
            VERDE = Color.rgb(48, 209, 88), LARANJA = Color.rgb(255, 159, 10), VERMELHO = Color.rgb(255, 105, 97);

    private TextView tStatus, tAdaptador, tMsg, tVoz;
    private Indicadores ind;
    private EditText eUrl;
    private Button bConectar;
    private FrameLayout raiz;
    private final Handler h = new Handler();
    private boolean jaAbriu = false, conectando = false, editando = false;

    private final Runnable atualiza = new Runnable() {
        public void run() {
            if (tStatus != null) {
                long seg = ObdService.ultimaLeitura == 0 ? -1 : (System.currentTimeMillis() - ObdService.ultimaLeitura) / 1000;
                ind.atualiza();
                tStatus.setText((ObdService.obdOk ? "● " : "○ ") + ObdService.status
                        + "\nÚltima leitura: " + (seg < 0 ? "nenhuma ainda" : "há " + seg + " s")
                        + "   ·   enviadas " + ObdService.enviadas + "   ·   na fila " + ObdService.fila);
                tStatus.setTextColor(ObdService.obdOk ? VERDE : LARANJA);
                tAdaptador.setText("Adaptador: " + (ObdService.adaptador.length() > 0 ? ObdService.adaptador : prefs().getString("nome", "automático")));
            }
            h.postDelayed(this, 1000);
        }
    };

    SharedPreferences prefs() { return ObdService.prefs(this); }

    int dp(int v) { return (int) (v * getResources().getDisplayMetrics().density); }

    GradientDrawable fundo(int cor, int raio) {
        GradientDrawable g = new GradientDrawable();
        g.setColor(cor);
        g.setCornerRadius(dp(raio));
        return g;
    }

    TextView texto(String s, int sp, int cor, boolean negrito) {
        TextView t = new TextView(this);
        t.setText(s);
        t.setTextSize(sp);
        t.setTextColor(cor);
        t.setGravity(Gravity.CENTER_HORIZONTAL);
        t.setLineSpacing(0, 1.15f);
        if (negrito) t.setTypeface(Typeface.create("sans-serif-medium", Typeface.NORMAL));
        return t;
    }

    Button botao(String s, boolean principal, View.OnClickListener l) {
        Button b = new Button(this);
        b.setText(s);
        b.setTextSize(principal ? 19 : 16);
        b.setAllCaps(false);
        b.setTextColor(TINTA);
        b.setTypeface(Typeface.create("sans-serif-medium", Typeface.NORMAL));
        b.setBackground(fundo(principal ? AZUL : CAMPO, principal ? 28 : 22));
        b.setStateListAnimator(null);
        b.setOnClickListener(l);
        return b;
    }

    LinearLayout.LayoutParams lp(int w, int hgt, int topo) {
        LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(w, hgt);
        p.topMargin = dp(topo);
        return p;
    }

    /** Ícone do Bino centralizado, com o título e a frase de apoio. */
    void cabecalho(LinearLayout c, String titulo, String sub) {
        ImageView ic = new ImageView(this);
        ic.setImageResource(getApplicationInfo().icon);
        c.addView(ic, lp(dp(72), dp(72), 0));
        c.addView(texto(titulo, 26, TINTA, true), lp(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT, 14));
        if (sub != null) c.addView(texto(sub, 16, MUDO, false), lp(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT, 6));
    }

    LinearLayout cartao() {
        LinearLayout c = new LinearLayout(this);
        c.setOrientation(LinearLayout.VERTICAL);
        c.setGravity(Gravity.CENTER_HORIZONTAL);
        c.setBackground(fundo(CARTAO, 24));
        c.setPadding(dp(32), dp(28), dp(32), dp(28));
        return c;
    }

    void mostra(View cartao) {
        raiz.removeAllViews();
        ScrollView sv = new ScrollView(this);
        sv.setFillViewport(true);
        FrameLayout meio = new FrameLayout(this);
        meio.setPadding(dp(24), dp(20), dp(24), dp(20));
        FrameLayout.LayoutParams p = new FrameLayout.LayoutParams(Math.min(dp(560), getResources().getDisplayMetrics().widthPixels - dp(48)),
                FrameLayout.LayoutParams.WRAP_CONTENT, Gravity.CENTER);
        meio.addView(cartao, p);
        sv.addView(meio, new FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT));
        raiz.addView(sv);
    }

    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        raiz = new FrameLayout(this);
        raiz.setBackgroundColor(FUNDO);
        setContentView(raiz);
        voz = new android.speech.tts.TextToSpeech(this, new android.speech.tts.TextToSpeech.OnInitListener() {
            public void onInit(int st) {
                vozCod = st == android.speech.tts.TextToSpeech.SUCCESS ? voz.setLanguage(new java.util.Locale("pt", "BR")) : -99;
                vozOk = vozCod >= 0;
                if (tVoz != null) tVoz.setText(vozMsg());
            }
        });
        desenha();
        if (Build.VERSION.SDK_INT >= 23 && checkSelfPermission(android.Manifest.permission.ACCESS_FINE_LOCATION) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(new String[]{android.Manifest.permission.ACCESS_FINE_LOCATION}, 1);
        }
        startService(new Intent(this, ObdService.class));
        if (getIntent().getBooleanExtra("auto", false)) abreSeConfigurado();
    }

    void desenha() {
        tStatus = null;
        h.removeCallbacks(consulta);
        if (editando || prefs().getString("url", "").length() == 0) {
            if (Servidor.HOST.length() > 0 && !digitar) telaCodigo(); else telaConectar();
        } else telaStatus();
    }

    /* ---------- conectar por código: o endereço vem no app, o Dono aprova na configuração do Bino ---------- */
    private boolean digitar = false;
    private String segredo = null, codigo = null;
    private long expiraEm = 0;
    private TextView tCodigo, tCodMsg;
    private Button bCodigo;

    void telaCodigo() {
        LinearLayout c = cartao();
        cabecalho(c, "Conectar ao seu servidor", codigo == null
                ? "Toque em Mostrar código. Depois aprove o mesmo código na configuração do Bino."
                : "Abra a configuração do Bino no celular ou no computador e aprove este código.");
        tCodigo = texto(codigo == null ? "" : codigo.substring(0, 3) + " " + codigo.substring(3), 56, TINTA, true);
        tCodigo.setLetterSpacing(0.12f);
        c.addView(tCodigo, lp(LinearLayout.LayoutParams.MATCH_PARENT, codigo == null ? 0 : LinearLayout.LayoutParams.WRAP_CONTENT, codigo == null ? 0 : 18));
        tCodMsg = texto("", 15, MUDO, false);
        tCodMsg.setMinHeight(dp(22));
        c.addView(tCodMsg, lp(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT, 12));
        bCodigo = botao(codigo == null ? "Mostrar código" : "Pedir outro código", codigo == null, new View.OnClickListener() { public void onClick(View v) { pedeCodigo(); } });
        c.addView(bCodigo, lp(LinearLayout.LayoutParams.MATCH_PARENT, dp(60), 10));
        TextView dig = texto("Digitar o endereço", 15, Color.rgb(62, 139, 255), false);
        dig.setPadding(0, dp(12), 0, dp(4));
        dig.setOnClickListener(new View.OnClickListener() { public void onClick(View v) { digitar = true; codigo = null; desenha(); } });
        c.addView(dig, lp(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT, 6));
        if (prefs().getString("url", "").length() > 0) {
            Button vol = botao("Cancelar", false, new View.OnClickListener() { public void onClick(View v) { editando = false; codigo = null; desenha(); } });
            c.addView(vol, lp(LinearLayout.LayoutParams.MATCH_PARENT, dp(52), 6));
        }
        mostra(c);
        if (codigo != null) { tCodMsg.setText("Esperando a aprovação…"); h.post(consulta); }
    }

    /** Segredo longo, só desta central: o código sozinho não serve para nada. */
    String novoSegredo() {
        byte[] b = new byte[32];
        new java.security.SecureRandom().nextBytes(b);
        return android.util.Base64.encodeToString(b, android.util.Base64.URL_SAFE | android.util.Base64.NO_PADDING | android.util.Base64.NO_WRAP);
    }

    /** POST JSON simples; devolve {código http, corpo} ou null sem rede. */
    String[] posta(String caminho, String json) {
        try {
            HttpURLConnection c = (HttpURLConnection) new URL(Servidor.HOST + caminho).openConnection();
            c.setConnectTimeout(8000);
            c.setReadTimeout(8000);
            c.setDoOutput(true);
            c.setRequestMethod("POST");
            c.setRequestProperty("Content-Type", "application/json");
            c.getOutputStream().write(json.getBytes("UTF-8"));
            int cod = c.getResponseCode();
            java.io.InputStream in = cod < 400 ? c.getInputStream() : c.getErrorStream();
            java.io.ByteArrayOutputStream o = new java.io.ByteArrayOutputStream();
            byte[] buf = new byte[1024];
            int n;
            while (in != null && (n = in.read(buf)) > 0) o.write(buf, 0, n);
            c.disconnect();
            return new String[]{String.valueOf(cod), o.toString("UTF-8")};
        } catch (java.io.IOException e) {
            return null;
        }
    }

    void pedeCodigo() {
        if (conectando) return;
        conectando = true;
        bCodigo.setEnabled(false);
        tCodMsg.setTextColor(MUDO);
        tCodMsg.setText("Pedindo um código…");
        segredo = novoSegredo();
        final String sg = segredo;
        new Thread(new Runnable() {
            public void run() {
                final String[] r = posta("/central/pedir", "{\"segredo\":\"" + sg + "\"}");
                h.post(new Runnable() {
                    public void run() {
                        conectando = false;
                        bCodigo.setEnabled(true);
                        try {
                            if (r == null) { tCodMsg.setTextColor(VERMELHO); tCodMsg.setText("Sem resposta do servidor. Confira a internet da central e tente de novo."); return; }
                            org.json.JSONObject o = new org.json.JSONObject(r[1]);
                            if (!"200".equals(r[0])) { tCodMsg.setTextColor(LARANJA); tCodMsg.setText(o.optString("erro", "Não deu agora.") + "."); return; }
                            codigo = o.getString("codigo");
                            expiraEm = System.currentTimeMillis() + o.optLong("expira_s", 600) * 1000;
                            desenha();
                        } catch (org.json.JSONException e) {
                            tCodMsg.setTextColor(VERMELHO); tCodMsg.setText("O servidor respondeu algo estranho. Tente de novo.");
                        }
                    }
                });
            }
        }).start();
    }

    /** Consulta a cada 3 s enquanto o código aparece na tela. */
    private final Runnable consulta = new Runnable() {
        public void run() {
            if (codigo == null || segredo == null || consultando) return;
            consultando = true;
            final String sg = segredo;
            new Thread(new Runnable() {
                public void run() {
                    final String[] r = posta("/central/consulta", "{\"segredo\":\"" + sg + "\"}");
                    h.post(new Runnable() { public void run() { trataConsulta(r); } });
                }
            }).start();
        }
    };

    private boolean consultando = false;

    void trataConsulta(String[] r) {
        consultando = false;
        h.removeCallbacks(consulta);
        if (codigo == null || tCodMsg == null) return;
        long resta = (expiraEm - System.currentTimeMillis()) / 1000;
        if (r == null) {
            tCodMsg.setTextColor(LARANJA);
            tCodMsg.setText("Sem internet agora. Continuo tentando…");
            h.postDelayed(consulta, 5000);
            return;
        }
        try {
            org.json.JSONObject o = new org.json.JSONObject(r[1]);
            String e = o.optString("estado", "");
            if ("aprovado".equals(e)) {
                String cam = o.optString("caminho", "");
                if (!cam.startsWith("/torque/")) { tCodMsg.setTextColor(VERMELHO); tCodMsg.setText("Resposta inválida do servidor. Peça outro código."); codigo = null; return; }
                prefs().edit().putString("url", Servidor.HOST + cam).apply();
                codigo = null; segredo = null; editando = false;
                tCodMsg.setTextColor(VERDE);
                tCodMsg.setText("Aprovado ✓ Abrindo o painel…");
                bCodigo.setEnabled(false);
                h.postDelayed(new Runnable() { public void run() { desenha(); abrePainel(); } }, 900);
                return;
            }
            if ("recusado".equals(e)) { codigo = null; segredo = null; desenha(); tCodMsg.setTextColor(VERMELHO); tCodMsg.setText("O pedido foi recusado na configuração do Bino."); return; }
            if ("expirado".equals(e) || resta <= 0) { codigo = null; segredo = null; desenha(); tCodMsg.setTextColor(LARANJA); tCodMsg.setText("O código venceu. Toque em Mostrar código para pedir outro."); return; }
            tCodMsg.setTextColor(MUDO);
            tCodMsg.setText("Esperando a aprovação · vale mais " + (resta / 60) + ":" + String.format(java.util.Locale.US, "%02d", resta % 60));
        } catch (org.json.JSONException ex) {
            tCodMsg.setTextColor(LARANJA);
            tCodMsg.setText("Resposta estranha do servidor. Continuo tentando…");
        }
        h.postDelayed(consulta, 3000);
    }

    /* ---------- sem servidor: um campo só e Conectar ---------- */
    void telaConectar() {
        LinearLayout c = cartao();
        cabecalho(c, "Conectar ao seu servidor", "Cole o endereço do Torque que aparece na página do servidor do Bino.");
        eUrl = new EditText(this);
        eUrl.setSingleLine(true);
        eUrl.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_URI);
        eUrl.setImeOptions(EditorInfo.IME_ACTION_GO);
        eUrl.setTextColor(TINTA);
        eUrl.setTextSize(17);
        eUrl.setHint("https://…/torque/…");
        eUrl.setHintTextColor(Color.rgb(110, 110, 115));
        eUrl.setBackground(fundo(CAMPO, 16));
        eUrl.setPadding(dp(18), 0, dp(18), 0);
        eUrl.setText(prefs().getString("url", ""));
        eUrl.setOnEditorActionListener(new TextView.OnEditorActionListener() {
            public boolean onEditorAction(TextView v, int a, android.view.KeyEvent e) { conecta(); return true; }
        });
        c.addView(eUrl, lp(LinearLayout.LayoutParams.MATCH_PARENT, dp(60), 24));
        tMsg = texto("", 15, MUDO, false);
        tMsg.setMinHeight(dp(22));
        c.addView(tMsg, lp(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT, 10));
        bConectar = botao("Conectar", true, new View.OnClickListener() { public void onClick(View v) { conecta(); } });
        c.addView(bConectar, lp(LinearLayout.LayoutParams.MATCH_PARENT, dp(60), 10));
        if (Servidor.HOST.length() > 0) {
            TextView cod = texto("Conectar com um código", 15, Color.rgb(62, 139, 255), false);
            cod.setPadding(0, dp(12), 0, dp(4));
            cod.setOnClickListener(new View.OnClickListener() { public void onClick(View v) { digitar = false; desenha(); } });
            c.addView(cod, lp(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT, 6));
        }
        if (prefs().getString("url", "").length() > 0) {
            Button vol = botao("Cancelar", false, new View.OnClickListener() { public void onClick(View v) { editando = false; digitar = false; desenha(); } });
            c.addView(vol, lp(LinearLayout.LayoutParams.MATCH_PARENT, dp(52), 10));
        }
        mostra(c);
    }

    void msg(String s, int cor) { if (tMsg != null) { tMsg.setText(s); tMsg.setTextColor(cor); } }

    /** Confere o endereço no servidor antes de salvar: assim o erro aparece aqui, e não no painel. */
    void conecta() {
        if (conectando) return;
        final String u = eUrl.getText().toString().trim().replaceAll("/+$", "");
        InputMethodManager im = (InputMethodManager) getSystemService(INPUT_METHOD_SERVICE);
        if (im != null) im.hideSoftInputFromWindow(eUrl.getWindowToken(), 0);
        if (u.length() == 0) { msg("Cole o endereço para continuar.", LARANJA); return; }
        if (!u.matches("https?://[^/\\s]+/torque/[A-Za-z0-9_-]{16,}")) {
            msg("Esse não parece o endereço do Torque. Ele termina em /torque/ seguido de um código longo.", LARANJA);
            return;
        }
        conectando = true;
        bConectar.setText("Conectando…");
        bConectar.setEnabled(false);
        msg("Conferindo o servidor…", MUDO);
        new Thread(new Runnable() {
            public void run() {
                String erro = null;
                try {
                    HttpURLConnection c = (HttpURLConnection) new URL(u.replace("/torque/", "/") + "/app-versao").openConnection();
                    c.setConnectTimeout(8000);
                    c.setReadTimeout(8000);
                    int cod = c.getResponseCode();
                    if (cod == 403 || cod == 404) erro = "O servidor respondeu, mas não aceitou esse código. Copie o endereço de novo.";
                    else if (cod != 200) erro = "O servidor está com problema agora (erro " + cod + "). Tente daqui a pouco.";
                    c.disconnect();
                } catch (java.net.UnknownHostException e) {
                    erro = "Não achei esse servidor. Confira o endereço ou a internet da central.";
                } catch (java.io.IOException e) {
                    erro = "Sem resposta do servidor. Confira a internet da central e tente de novo.";
                }
                final String fim = erro;
                h.post(new Runnable() {
                    public void run() {
                        conectando = false;
                        if (fim != null) {
                            bConectar.setText("Conectar");
                            bConectar.setEnabled(true);
                            msg(fim, VERMELHO);
                            return;
                        }
                        prefs().edit().putString("url", u).apply();
                        bConectar.setText("Conectado ✓");
                        msg("Tudo certo. Abrindo o painel…", VERDE);
                        editando = false;
                        digitar = false;
                        h.postDelayed(new Runnable() { public void run() { desenha(); abrePainel(); } }, 900);
                    }
                });
            }
        }).start();
    }

    /* ---------- com servidor: estado e ajustes do aparelho ---------- */
    void telaStatus() {
        LinearLayout c = cartao();
        cabecalho(c, "Bino", "Conectado ao seu servidor");
        ind = new Indicadores(this);
        LinearLayout.LayoutParams pi = lp(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT, 16);
        pi.gravity = Gravity.CENTER_HORIZONTAL;
        c.addView(ind, pi);
        tStatus = texto("", 16, LARANJA, false);
        c.addView(tStatus, lp(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT, 12));
        tAdaptador = texto("", 15, MUDO, false);
        c.addView(tAdaptador, lp(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT, 4));
        c.addView(botao("Abrir painel", true, new View.OnClickListener() { public void onClick(View v) { abrePainel(); } }),
                lp(LinearLayout.LayoutParams.MATCH_PARENT, dp(60), 20));

        LinearLayout par = new LinearLayout(this);
        par.setOrientation(LinearLayout.HORIZONTAL);
        LinearLayout.LayoutParams m1 = new LinearLayout.LayoutParams(0, dp(52), 1), m2 = new LinearLayout.LayoutParams(0, dp(52), 1);
        m1.rightMargin = dp(6); m2.leftMargin = dp(6);
        par.addView(botao("Adaptador OBD", false, new View.OnClickListener() { public void onClick(View v) { escolheAdaptador(); } }), m1);
        par.addView(botao("Trocar servidor", false, new View.OnClickListener() { public void onClick(View v) { editando = true; desenha(); } }), m2);
        c.addView(par, lp(LinearLayout.LayoutParams.MATCH_PARENT, dp(52), 10));

        tVoz = texto(vozCod == 0 ? "Voz: verificando…" : vozMsg(), 14, MUDO, false);
        tVoz.setOnClickListener(new View.OnClickListener() {
            public void onClick(View v) {
                if (vozOk) voz.speak("Em 300 metros, vire à direita.", android.speech.tts.TextToSpeech.QUEUE_FLUSH, null);
                else tVoz.setText(vozMsg());
            }
        });
        c.addView(tVoz, lp(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT, 16));

        Switch sim = new Switch(this);
        sim.setText("OBD simulado (teste em casa, sem o carro)");
        sim.setTextColor(MUDO);
        sim.setTextSize(14);
        sim.setChecked(prefs().getBoolean("simulado", false));
        sim.setOnCheckedChangeListener(new android.widget.CompoundButton.OnCheckedChangeListener() {
            public void onCheckedChanged(android.widget.CompoundButton x, boolean on) { prefs().edit().putBoolean("simulado", on).apply(); }
        });
        LinearLayout.LayoutParams ps = lp(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT, 10);
        ps.gravity = Gravity.CENTER_HORIZONTAL;
        c.addView(sim, ps);
        mostra(c);
    }

    @Override
    public void onRequestPermissionsResult(int code, String[] p, int[] r) {
        // Reinicia o serviço para ligar o GPS com a permissão nova.
        stopService(new Intent(this, ObdService.class));
        startService(new Intent(this, ObdService.class));
    }

    void abreSeConfigurado() {
        if (!jaAbriu && prefs().getString("url", "").length() > 0) {
            jaAbriu = true;
            h.postDelayed(new Runnable() { public void run() { abrePainel(); } }, 1500);
        }
    }

    void abrePainel() {
        if (prefs().getString("url", "").length() == 0) { editando = true; desenha(); return; }
        startActivity(new Intent(this, PainelActivity.class));
    }

    void escolheAdaptador() {
        BluetoothAdapter ba = BluetoothAdapter.getDefaultAdapter();
        if (ba == null) { tAdaptador.setText("Esta central não tem Bluetooth."); return; }
        final List<BluetoothDevice> lista = new ArrayList<BluetoothDevice>(ba.getBondedDevices());
        if (lista.isEmpty()) { tAdaptador.setText("Nenhum aparelho pareado. Pareie o adaptador OBD no Bluetooth da central."); return; }
        String[] nomes = new String[lista.size()];
        for (int i = 0; i < lista.size(); i++) nomes[i] = lista.get(i).getName() + "  ·  " + lista.get(i).getAddress();
        new AlertDialog.Builder(this).setTitle("Adaptador OBD").setItems(nomes, new DialogInterface.OnClickListener() {
            public void onClick(DialogInterface d, int i) {
                prefs().edit().putString("mac", lista.get(i).getAddress()).putString("nome", lista.get(i).getName()).apply();
            }
        }).show();
    }

    @Override
    protected void onResume() { super.onResume(); h.post(atualiza); if (codigo != null) h.post(consulta); }

    @Override
    protected void onPause() { super.onPause(); h.removeCallbacks(atualiza); h.removeCallbacks(consulta); }

    private android.speech.tts.TextToSpeech voz;
    private boolean vozOk = false;
    private int vozCod = 0;

    private String vozMsg() {
        if (vozOk) return "Voz em português pronta · toque para testar";
        if (vozCod == -99) return "Voz indisponível: instale o Google Text-to-Speech (Play Store) e reabra o app.";
        return "Voz sem português: em Saída de texto para voz, baixe a voz em português do Brasil.";
    }

    @Override
    protected void onDestroy() {
        if (voz != null) voz.shutdown();
        super.onDestroy();
    }
}
