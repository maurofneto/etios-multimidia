package app.etios.central;

import android.content.Context;
import android.graphics.Color;
import android.graphics.drawable.GradientDrawable;
import android.net.ConnectivityManager;
import android.net.NetworkInfo;
import android.view.Gravity;
import android.widget.LinearLayout;
import android.widget.TextView;

/**
 * Faixa fina com 3 indicadores nativos (não depende da rede): OBD, Internet e GPS.
 * Verde = ok, amarelo = parcial/antigo, vermelho = sem conexão.
 */
public class Indicadores extends LinearLayout {
    static final int VERDE = Color.rgb(48, 209, 88), AMARELO = Color.rgb(255, 159, 10), VERMELHO = Color.rgb(255, 69, 58);
    private final TextView obd, net, gps;

    public Indicadores(Context c) {
        super(c);
        setOrientation(HORIZONTAL);
        setGravity(Gravity.CENTER_VERTICAL);
        int p = dp(10);
        setPadding(p, dp(4), p, dp(4));
        GradientDrawable fundo = new GradientDrawable();
        fundo.setColor(Color.argb(210, 20, 20, 22));
        fundo.setCornerRadius(dp(14));
        setBackground(fundo);
        obd = item(); net = item(); gps = item();
        atualiza();
    }

    int dp(int v) { return (int) (v * getResources().getDisplayMetrics().density); }

    TextView item() {
        TextView t = new TextView(getContext());
        t.setTextSize(13);
        t.setTextColor(Color.rgb(229, 229, 234));
        t.setPadding(dp(6), 0, dp(6), 0);
        addView(t);
        return t;
    }

    static void marca(TextView t, int cor, String texto) {
        String bola = "●  ";
        android.text.SpannableString s = new android.text.SpannableString(bola + texto);
        s.setSpan(new android.text.style.ForegroundColorSpan(cor), 0, 1, 0);
        t.setText(s);
    }

    static boolean temRede(Context c) {
        try {
            NetworkInfo ni = ((ConnectivityManager) c.getSystemService(Context.CONNECTIVITY_SERVICE)).getActiveNetworkInfo();
            return ni != null && ni.isConnected();
        } catch (Exception e) {
            return true;
        }
    }

    boolean temRede() {
        try {
            ConnectivityManager cm = (ConnectivityManager) getContext().getSystemService(Context.CONNECTIVITY_SERVICE);
            NetworkInfo ni = cm.getActiveNetworkInfo();
            return ni != null && ni.isConnected();
        } catch (Exception e) {
            return false;
        }
    }

    /** Estado dos 3 indicadores em JSON, para o painel /v3 desenhar os ícones (ponte JavaScript). */
    public static String statusJson(Context c, String versao) {
        long agora = System.currentTimeMillis();
        String obd = ObdService.obdOk && agora - ObdService.ultimaLeitura < 10000 ? "ok"
                : ObdService.status.startsWith("conectando") ? "conectando" : "off";
        boolean rede = false;
        int nivel = -1;
        try {
            ConnectivityManager cm = (ConnectivityManager) c.getSystemService(Context.CONNECTIVITY_SERVICE);
            NetworkInfo ni = cm.getActiveNetworkInfo();
            rede = ni != null && ni.isConnected();
            if (rede && ni.getType() == ConnectivityManager.TYPE_WIFI) {
                android.net.wifi.WifiManager w = (android.net.wifi.WifiManager) c.getApplicationContext().getSystemService(Context.WIFI_SERVICE);
                nivel = android.net.wifi.WifiManager.calculateSignalLevel(w.getConnectionInfo().getRssi(), 4);
            }
        } catch (Exception e) { /* sem permissão */ }
        boolean enviando = agora - ObdService.ultimoEnvioOk < 15000 || ObdService.fila <= 1;
        String net = !rede ? "off" : (!enviando || (nivel >= 0 && nivel <= 1)) ? "fraco" : "ok";
        long idadeGps = agora - ObdService.ultimoGps;
        float prec = ObdService.precisaoGps;
        String gps = ObdService.ultimoGps > 0 && idadeGps < 10000 ? (prec > 0 && prec <= 25 ? "ok" : "fraco")
                : ObdService.ultimoGps > 0 ? "fraco" : "off";
        return "{\"obd\":\"" + obd + "\",\"net\":\"" + net + "\",\"fila\":" + ObdService.fila
                + ",\"wifi\":" + nivel + ",\"gps\":\"" + gps + "\",\"sat\":" + ObdService.satelites
                + ",\"satVistos\":" + ObdService.satelitesVistos + ",\"precisao\":" + Math.round(prec)
                + ",\"enviadas\":" + ObdService.enviadas + ",\"app\":\"" + versao + "\"}";
    }

    public void atualiza() {
        long agora = System.currentTimeMillis();
        // OBD
        boolean obdVivo = ObdService.obdOk && agora - ObdService.ultimaLeitura < 10000;
        if (obdVivo) marca(obd, VERDE, "OBD");
        else if (ObdService.status.startsWith("conectando")) marca(obd, AMARELO, "OBD conectando");
        else marca(obd, VERMELHO, "OBD desligado");
        // Internet: só é verde se o homelab aceitou um envio há pouco (ou se não há nada a enviar)
        boolean rede = temRede();
        boolean enviando = agora - ObdService.ultimoEnvioOk < 15000;
        String fila = ObdService.fila > 1 ? " · fila " + ObdService.fila : "";
        if (rede && (enviando || ObdService.fila <= 1)) marca(net, VERDE, "Internet" + fila);
        else if (rede) marca(net, AMARELO, "Internet sem resposta" + fila);
        else marca(net, VERMELHO, "Sem internet" + fila);
        // GPS
        long idadeGps = agora - ObdService.ultimoGps;
        String sat = ObdService.satelitesVistos > 0 ? " " + ObdService.satelites + "/" + ObdService.satelitesVistos + " sat" : "";
        if (ObdService.ultimoGps > 0 && idadeGps < 10000) {
            float prec = ObdService.precisaoGps;
            marca(gps, prec > 0 && prec <= 25 ? VERDE : AMARELO, "GPS" + sat + (prec > 0 ? " · " + Math.round(prec) + " m" : ""));
        } else if (ObdService.ultimoGps > 0) {
            marca(gps, AMARELO, "GPS sem sinal há " + (idadeGps / 1000) + " s" + sat);
        } else {
            marca(gps, VERMELHO, "GPS procurando" + sat);
        }
    }
}
