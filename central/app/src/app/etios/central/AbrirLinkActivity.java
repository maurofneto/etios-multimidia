package app.etios.central;

import android.app.Activity;
import android.content.Intent;
import android.net.Uri;
import android.os.Bundle;
import android.os.Handler;
import android.widget.Toast;
import java.net.HttpURLConnection;
import java.net.URL;

/** 0.26: "Abrir com Bino" para endereços e links de mapa. Traça a rota no painel. Nada vai para o log. */
public class AbrirLinkActivity extends Activity {
    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        Intent in = getIntent();
        Uri u = in.getData();
        String link = u != null ? u.toString() : in.getStringExtra(Intent.EXTRA_TEXT);
        if (link != null) {
            int p = link.indexOf("http");
            if (u == null && p > 0) link = link.substring(p).split("\\s")[0]; // texto compartilhado com o link no meio
        }
        final String l = link;
        String[] d = LinkMapa.le(l);
        if (d != null || l == null || !curto(l)) { abre(d); return; }
        // Link curto (maps.app.goo.gl): segue o redirecionamento para achar o endereço.
        final Handler h = new Handler();
        new Thread(new Runnable() { public void run() {
            final String[] r = LinkMapa.le(expande(l));
            h.post(new Runnable() { public void run() { abre(r); } });
        } }).start();
    }

    static boolean curto(String l) { String x = l.toLowerCase(); return x.contains("goo.gl/") || x.contains("maps.app.goo.gl"); }

    static String expande(String l) {
        String atual = l;
        for (int i = 0; i < 5; i++) {
            HttpURLConnection c = null;
            try {
                c = (HttpURLConnection) new URL(atual).openConnection();
                c.setInstanceFollowRedirects(false);
                c.setConnectTimeout(6000); c.setReadTimeout(6000);
                c.setRequestMethod("HEAD");
                String loc = c.getHeaderField("Location");
                if (loc == null) return atual;
                atual = new URL(new URL(atual), loc).toString();
                if (LinkMapa.le(atual) != null) return atual;
            } catch (Exception e) { return atual; } finally { if (c != null) c.disconnect(); }
        }
        return atual;
    }

    void abre(String[] d) {
        if (d == null) {
            Toast.makeText(this, "Não reconheci esse endereço.", Toast.LENGTH_LONG).show();
            finish();
            return;
        }
        Intent i;
        if (ObdService.prefs(this).getString("url", "").length() == 0) {
            i = new Intent(this, MainActivity.class);
        } else {
            i = new Intent(this, PainelActivity.class);
            i.putExtra("bino_acao", "destino");
            i.putExtra("nome", d[0]);
            if (d[1] != null) { i.putExtra("lat", d[1]); i.putExtra("lon", d[2]); }
        }
        i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_SINGLE_TOP);
        startActivity(i);
        finish();
    }
}
