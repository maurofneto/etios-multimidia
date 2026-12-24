package app.etios.central;

import android.content.BroadcastReceiver;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.content.pm.ApplicationInfo;
import android.media.AudioManager;
import android.media.session.MediaController;
import android.media.session.MediaSessionManager;
import android.media.session.PlaybackState;
import org.json.JSONArray;
import org.json.JSONObject;
import java.util.List;

/**
 * 0.11: diagnóstico de música e ligações da central (só nomes de apps e de avisos, nunca conteúdo).
 * Escuta avisos comuns de centrais Android chinesas e do Bluetooth; guarda os últimos em memória.
 */
public class Diag {
    static final java.util.LinkedList<String> avisos = new java.util.LinkedList<String>();
    static volatile String ultTitulo = null, ultArtista = null; static volatile long ultQuando = 0;
    static boolean iniciado = false;

    static final String[] ACOES = {
        "com.android.music.metachanged", "com.android.music.playstatechanged",
        "com.spotify.music.metadatachanged", "com.android.music.musicservicecommand",
        "android.bluetooth.avrcp-controller.profile.action.TRACK_EVENT",
        "android.bluetooth.avrcp-controller.profile.action.CONNECTION_STATE_CHANGED",
        "android.bluetooth.a2dp-sink.profile.action.CONNECTION_STATE_CHANGED",
        "android.bluetooth.a2dp-sink.profile.action.PLAYING_STATE_CHANGED",
        "android.bluetooth.headsetclient.profile.action.AG_CALL_CHANGED",
        "android.bluetooth.headsetclient.profile.action.CONNECTION_STATE_CHANGED",
        "com.microntek.music.report", "com.microntek.bt.report", "com.microntek.btmusic.report",
        "com.syu.music.info", "com.syu.bt.state", "com.syu.ms.btmusic", "com.syu.bt.call",
        "com.fyt.btmusic.info", "com.fyt.bt.state", "com.hct.btmusic.id3", "com.nwd.action.ACTION_BT_MUSIC_ID3",
        "com.ts.bt.music.id3", "com.autochips.bt.music", "android.intent.action.PHONE_STATE",
        "com.android.bluetooth.btservice.action.ID3", "cn.kuwo.kwmusicauto.action.PLAYER_INFO",
        "com.tw.bt.callstate", "com.tw.bt.CALL_STATE", "com.tw.bt.state", "com.tw.bt.phone", "com.tw.bt.incoming",
        "com.tw.bluetooth.call", "com.tw.bt.action.CALL", "com.tw.mcu.bt", "com.tw.bt.hfp", "android.intent.action.NEW_OUTGOING_CALL",
        "android.bluetooth.headset.profile.action.AUDIO_STATE_CHANGED", "android.media.SCO_AUDIO_STATE_CHANGED", "android.media.ACTION_SCO_AUDIO_STATE_UPDATED"
    };

    /* 0.13: modo de áudio do Android (2 = em ligação, 3 = em comunicação). Muitas centrais mudam o modo durante a ligação Bluetooth. */
    static volatile int modoAudio = 0; static volatile boolean scoAudio = false;
    static final java.util.LinkedList<String> modos = new java.util.LinkedList<String>();
    static void vigiaModo(final Context c) {
        final AudioManager am = (AudioManager) c.getApplicationContext().getSystemService(Context.AUDIO_SERVICE);
        Thread t = new Thread(new Runnable() { public void run() {
            int ant = -9; boolean antS = false;
            while (true) {
                try { int m = am.getMode(); boolean s = am.isBluetoothScoOn(); modoAudio = m; scoAudio = s;
                    if (m != ant || s != antS) { ant = m; antS = s; String h = new java.text.SimpleDateFormat("HH:mm:ss").format(new java.util.Date());
                        synchronized (modos) { modos.addFirst(h + " modo=" + m + " sco=" + s); while (modos.size() > 12) modos.removeLast(); } }
                    Thread.sleep(1000);
                } catch (Exception e) { try { Thread.sleep(3000); } catch (Exception x) { } }
            }
        } }); t.setDaemon(true); t.start();
    }

    static void inicia(Context c) {
        if (iniciado) return; iniciado = true;
        try { vigiaModo(c); } catch (Exception ignorado) { }
        IntentFilter f = new IntentFilter();
        for (String a : ACOES) f.addAction(a);
        c.getApplicationContext().registerReceiver(new BroadcastReceiver() {
            @Override public void onReceive(Context x, Intent i) {
                String a = i.getAction(); StringBuilder ks = new StringBuilder();
                android.os.Bundle e = i.getExtras();
                if (e != null) for (String k : e.keySet()) { if (ks.length() < 120) ks.append(k).append(','); }
                synchronized (avisos) { avisos.addFirst(a + " [" + ks + "]"); while (avisos.size() > 12) avisos.removeLast(); }
                if (e != null) {
                    String t = pega(e, "track", "title", "TITLE", "name", "id3_title", "music_title", "song");
                    String r = pega(e, "artist", "ARTIST", "id3_artist", "singer", "music_artist");
                    if (t != null) { ultTitulo = t; ultArtista = r; ultQuando = System.currentTimeMillis(); }
                }
            }
        }, f);
    }

    static String pega(android.os.Bundle e, String... ks) {
        for (String k : ks) { Object o = e.get(k); if (o instanceof CharSequence && o.toString().length() > 0) return o.toString(); }
        return null;
    }

    static String json(Context c) {
        try {
            JSONObject o = new JSONObject();
            JSONArray pk = new JSONArray();
            for (ApplicationInfo ai : c.getPackageManager().getInstalledApplications(0)) {
                String p = ai.packageName.toLowerCase();
                if (p.matches(".*(bt|blue|phone|dial|music|media|mcu|microntek|syu|fyt|hct|nwd|autochips|carui|radio|launcher|avrcp|a2dp).*")
                        && !p.startsWith("com.google") && !p.startsWith("com.spotify")) pk.put(ai.packageName);
            }
            o.put("apps", pk);
            JSONArray ss = new JSONArray();
            try {
                MediaSessionManager m = (MediaSessionManager) c.getSystemService(Context.MEDIA_SESSION_SERVICE);
                List<MediaController> l = m.getActiveSessions(new ComponentName(c, Notificacoes.class));
                for (MediaController mc : l) { PlaybackState st = mc.getPlaybackState(); ss.put(mc.getPackageName() + "|" + (st == null ? "?" : st.getState())); }
            } catch (Exception ex) { ss.put("sem acesso"); }
            o.put("sessoes", ss);
            AudioManager am = (AudioManager) c.getSystemService(Context.AUDIO_SERVICE);
            o.put("somAtivo", am.isMusicActive());
            o.put("a2dp", am.isBluetoothA2dpOn());
            JSONArray av = new JSONArray(); synchronized (avisos) { for (String s : avisos) av.put(s); }
            o.put("avisos", av);
            o.put("modoAudio", modoAudio); o.put("sco", scoAudio);
            JSONArray mh = new JSONArray(); synchronized (modos) { for (String s : modos) mh.put(s); }
            o.put("modos", mh);
            return o.toString();
        } catch (Exception e) { return "{}"; }
    }

    /** Música percebida por aviso da central (título/artista), se houver, nos últimos 10 min. */
    static String musica(Context c) {
        try {
            JSONObject o = new JSONObject();
            AudioManager am = (AudioManager) c.getSystemService(Context.AUDIO_SERVICE);
            o.put("somAtivo", am.isMusicActive());
            if (ultTitulo != null && System.currentTimeMillis() - ultQuando < 600000) { o.put("titulo", ultTitulo); o.put("artista", ultArtista == null ? "" : ultArtista); }
            return o.toString();
        } catch (Exception e) { return "{}"; }
    }
}
