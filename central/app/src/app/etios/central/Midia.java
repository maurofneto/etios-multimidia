package app.etios.central;

import android.bluetooth.BluetoothAdapter;
import android.bluetooth.BluetoothDevice;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.media.AudioManager;
import android.media.MediaMetadata;
import android.media.session.MediaController;
import android.media.session.MediaSessionManager;
import android.media.session.PlaybackState;
import android.net.Uri;
import android.os.SystemClock;
import android.provider.Settings;
import android.view.KeyEvent;

import java.lang.reflect.Method;
import java.util.List;

/** Mídia, telefone e aparelhos Bluetooth para o painel. Tudo devolvido em JSON simples. */
final class Midia {
    private Midia() {}

    static boolean permitido(Context c) {
        String s = Settings.Secure.getString(c.getContentResolver(), "enabled_notification_listeners");
        return s != null && s.contains(c.getPackageName());
    }

    static MediaController sessao(Context c) {
        try {
            MediaSessionManager m = (MediaSessionManager) c.getSystemService(Context.MEDIA_SESSION_SERVICE);
            List<MediaController> l = m.getActiveSessions(new ComponentName(c, Notificacoes.class));
            MediaController melhor = null;
            for (MediaController mc : l) {
                PlaybackState st = mc.getPlaybackState();
                if (st != null && st.getState() == PlaybackState.STATE_PLAYING) return mc;
                if (melhor == null) melhor = mc;
            }
            return melhor;
        } catch (Exception e) { return null; } // sem acesso a notificações
    }

    static String capaChave = null, capaUrl = "";
    /** 0.12: capa da música atual (da sessão de mídia), reduzida, como data URL; vazio se não houver. */
    static String capa(Context c) {
        try {
            MediaController mc = permitido(c) ? sessao(c) : null;
            MediaMetadata md = mc == null ? null : mc.getMetadata();
            if (md == null) return "";
            String k = mc.getPackageName() + "|" + md.getString(MediaMetadata.METADATA_KEY_TITLE);
            if (k.equals(capaChave)) return capaUrl;
            android.graphics.Bitmap bm = md.getBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART);
            if (bm == null) bm = md.getBitmap(MediaMetadata.METADATA_KEY_ART);
            if (bm == null) bm = md.getBitmap(MediaMetadata.METADATA_KEY_DISPLAY_ICON);
            String u = "";
            if (bm != null) {
                android.graphics.Bitmap r = android.graphics.Bitmap.createScaledBitmap(bm, 200, 200, true);
                java.io.ByteArrayOutputStream o = new java.io.ByteArrayOutputStream();
                r.compress(android.graphics.Bitmap.CompressFormat.JPEG, 80, o);
                u = "data:image/jpeg;base64," + android.util.Base64.encodeToString(o.toByteArray(), android.util.Base64.NO_WRAP);
            }
            capaChave = k; capaUrl = u; return u;
        } catch (Exception e) { return ""; }
    }

    static String json(Context c) {
        boolean ok = permitido(c);
        MediaController mc = ok ? sessao(c) : null;
        StringBuilder b = new StringBuilder("{\"permitido\":").append(ok);
        if (mc != null) {
            MediaMetadata md = mc.getMetadata();
            PlaybackState st = mc.getPlaybackState();
            b.append(",\"app\":").append(q(nomeApp(c, mc.getPackageName())));
            if (md != null) {
                b.append(",\"titulo\":").append(q(md.getString(MediaMetadata.METADATA_KEY_TITLE)));
                String art = md.getString(MediaMetadata.METADATA_KEY_ARTIST);
                if (art == null) art = md.getString(MediaMetadata.METADATA_KEY_ALBUM_ARTIST);
                b.append(",\"artista\":").append(q(art));
                b.append(",\"duracao\":").append(md.getLong(MediaMetadata.METADATA_KEY_DURATION) / 1000);
            }
            if (st != null) {
                long pos = st.getPosition();
                if (st.getState() == PlaybackState.STATE_PLAYING && st.getLastPositionUpdateTime() > 0)
                    pos += (long) ((SystemClock.elapsedRealtime() - st.getLastPositionUpdateTime()) * st.getPlaybackSpeed());
                b.append(",\"tocando\":").append(st.getState() == PlaybackState.STATE_PLAYING);
                b.append(",\"posicao\":").append(Math.max(0, pos / 1000));
            }
        }
        return b.append('}').toString();
    }

    static String nomeApp(Context c, String pacote) {
        try { return c.getPackageManager().getApplicationLabel(c.getPackageManager().getApplicationInfo(pacote, 0)).toString(); }
        catch (Exception e) { return pacote; }
    }

    /** tocar, pausar, alternar, proxima, anterior. Sem acesso a notificações, manda a tecla de mídia ao sistema. */
    static void comando(Context c, String cmd) {
        MediaController mc = permitido(c) ? sessao(c) : null;
        if (mc != null) {
            MediaController.TransportControls t = mc.getTransportControls();
            PlaybackState st = mc.getPlaybackState();
            boolean tocando = st != null && st.getState() == PlaybackState.STATE_PLAYING;
            if (cmd.equals("proxima")) t.skipToNext();
            else if (cmd.equals("anterior")) t.skipToPrevious();
            else if (cmd.equals("pausar") || (cmd.equals("alternar") && tocando)) t.pause();
            else t.play();
            return;
        }
        int k = cmd.equals("proxima") ? KeyEvent.KEYCODE_MEDIA_NEXT : cmd.equals("anterior") ? KeyEvent.KEYCODE_MEDIA_PREVIOUS
                : cmd.equals("pausar") ? KeyEvent.KEYCODE_MEDIA_PAUSE : cmd.equals("tocar") ? KeyEvent.KEYCODE_MEDIA_PLAY : KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE;
        AudioManager am = (AudioManager) c.getSystemService(Context.AUDIO_SERVICE);
        am.dispatchMediaKeyEvent(new KeyEvent(KeyEvent.ACTION_DOWN, k));
        am.dispatchMediaKeyEvent(new KeyEvent(KeyEvent.ACTION_UP, k));
    }

    static void abrePermissao(Context c) {
        try { c.startActivity(new Intent("android.settings.ACTION_NOTIFICATION_LISTENER_SETTINGS").addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)); }
        catch (Exception e) { c.startActivity(new Intent(Settings.ACTION_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)); }
    }

    /** Abre o discador (o da central, que liga pelo Bluetooth do celular). Com número, já preenche. */
    static boolean discador(Context c, String numero) {
        try {
            Intent i = new Intent(Intent.ACTION_DIAL);
            if (numero != null && numero.replaceAll("[^0-9+]", "").length() > 0) i.setData(Uri.parse("tel:" + numero.replaceAll("[^0-9+]", "")));
            if (i.resolveActivity(c.getPackageManager()) != null) { c.startActivity(i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)); return true; }
        } catch (Exception e) { }
        // 0.12: sem discador padrão, abre o app de telefone Bluetooth da central (procura pelo nome do pacote)
        String[] pref = {"com.tw.bt", "btphone", "bt.phone", "bluetoothphone", "bt.dial", "btdial", "dialer", "bluetooth", "phone", ".bt"};
        android.content.pm.PackageManager pm = c.getPackageManager();
        java.util.List<android.content.pm.ApplicationInfo> apps = pm.getInstalledApplications(0);
        for (String k : pref) for (android.content.pm.ApplicationInfo ai : apps) {
            String pk = ai.packageName.toLowerCase();
            if (!pk.contains(k) || pk.startsWith("com.google") || pk.equals("com.android.bluetooth") && !k.equals("bluetooth")) continue;
            Intent l = pm.getLaunchIntentForPackage(ai.packageName);
            if (l == null) continue;
            try { c.startActivity(l.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)); return true; } catch (Exception e) { }
        }
        return false;
    }

    /* 0.16: apps de mídia instalados (música, rádio, Bluetooth, vídeo) para os botões da aba Mídia */
    static final String[] AUDIO = {"com.spotify.music", "com.tw.music", "com.tw.radio", "com.tw.bt", "com.google.android.apps.youtube.music", "deezer.android.app", "com.amazon.mp3", "com.soundcloud.android", "com.google.android.music", "com.apple.android.music", "br.com.uol.radios", "tunein.player", "com.audible.application", "com.tw.usb", "com.tw.media"};
    static final String[] VIDEO = {"com.netflix.mediaclient", "com.google.android.youtube", "com.amazon.avod.thirdpartyclient", "com.globo.globotv", "com.disney.disneyplus", "com.hbo.hbonow", "com.wbd.stream", "com.tw.video", "com.mxtech.videoplayer.ad", "org.videolan.vlc"};
    static String appsCache = null; static long appsEm = 0;
    static java.util.Set<String> appsOk = new java.util.HashSet<String>();
    static boolean tem(String[] l, String p) { for (String x : l) if (x.equals(p)) return true; return false; }
    static String apps(Context c) {
        if (appsCache != null && SystemClock.elapsedRealtime() - appsEm < 600000) return appsCache;
        android.content.pm.PackageManager pm = c.getPackageManager();
        java.util.LinkedHashMap<String, String> tipo = new java.util.LinkedHashMap<String, String>();
        try {
            for (android.content.pm.ResolveInfo r : pm.queryIntentActivities(new Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_APP_MUSIC), 0)) tipo.put(r.activityInfo.packageName, "a");
            for (android.content.pm.ResolveInfo r : pm.queryIntentActivities(new Intent("android.intent.action.MUSIC_PLAYER"), 0)) tipo.put(r.activityInfo.packageName, "a");
            for (android.content.pm.ResolveInfo r : pm.queryIntentServices(new Intent("android.media.browse.MediaBrowserService"), 0)) tipo.put(r.serviceInfo.packageName, "a");
        } catch (Exception e) { }
        for (android.content.pm.ApplicationInfo ai : pm.getInstalledApplications(0)) {
            String pk = ai.packageName, lo = pk.toLowerCase();
            if (tem(VIDEO, pk)) tipo.put(pk, "v");
            else if (tem(AUDIO, pk)) tipo.put(pk, "a");
            else if (!tipo.containsKey(pk) && (lo.contains("radio") || lo.contains("music") || lo.contains("musica") || lo.contains("podcast"))) tipo.put(pk, "a");
            else if (!tipo.containsKey(pk) && (lo.contains("video") || lo.contains("youtube") || lo.contains("netflix"))) tipo.put(pk, "v");
        }
        StringBuilder b = new StringBuilder("{\"apps\":[");
        java.util.Set<String> ok = new java.util.HashSet<String>();
        int n = 0;
        for (java.util.Map.Entry<String, String> e : tipo.entrySet()) {
            String pk = e.getKey();
            if (pk.equals(c.getPackageName()) || pk.startsWith("com.android.") && !pk.equals("com.android.music")) continue;
            if (pm.getLaunchIntentForPackage(pk) == null) continue;
            String nome = nomeApp(c, pk), ic = "";
            try {
                android.graphics.drawable.Drawable dr = pm.getApplicationIcon(pk);
                android.graphics.Bitmap bm = android.graphics.Bitmap.createBitmap(72, 72, android.graphics.Bitmap.Config.ARGB_8888);
                android.graphics.Canvas cv = new android.graphics.Canvas(bm);
                dr.setBounds(0, 0, 72, 72); dr.draw(cv);
                java.io.ByteArrayOutputStream o = new java.io.ByteArrayOutputStream();
                bm.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, o);
                ic = android.util.Base64.encodeToString(o.toByteArray(), android.util.Base64.NO_WRAP);
            } catch (Exception x) { }
            ok.add(pk);
            b.append(n++ > 0 ? "," : "").append("{\"p\":").append(q(pk)).append(",\"n\":").append(q(nome)).append(",\"t\":\"").append(e.getValue()).append("\",\"ic\":").append(q(ic)).append('}');
            if (n >= 16) break;
        }
        appsOk = ok; appsCache = b.append("]}").toString(); appsEm = SystemClock.elapsedRealtime();
        return appsCache;
    }
    /** Abre um app da lista de mídia (só os da lista, para a página não abrir qualquer app). */
    static boolean abreApp(Context c, String pacote) {
        if (pacote == null) return false;
        if (appsCache == null) apps(c);
        if (!appsOk.contains(pacote)) return false;
        try {
            Intent l = c.getPackageManager().getLaunchIntentForPackage(pacote);
            if (l == null) return false;
            c.startActivity(l.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)); return true;
        } catch (Exception e) { return false; }
    }

    /** Aparelhos pareados e se estão conectados agora (para os perfis: o celular de cada um dispensa o PIN). */
    static String bluetooth() {
        BluetoothAdapter ba = BluetoothAdapter.getDefaultAdapter();
        if (ba == null) return "[]";
        StringBuilder b = new StringBuilder("[");
        try {
            Method con = BluetoothDevice.class.getMethod("isConnected");
            int i = 0;
            for (BluetoothDevice d : ba.getBondedDevices()) {
                String n = d.getName() == null ? "" : d.getName();
                if (n.toUpperCase().contains("OBD") || n.toUpperCase().contains("V-LINK") || n.toUpperCase().contains("ELM")) continue;
                boolean c = false;
                try { c = (Boolean) con.invoke(d); } catch (Exception e) { /* método oculto ausente */ }
                b.append(i++ > 0 ? "," : "").append("{\"nome\":").append(q(n)).append(",\"mac\":").append(q(d.getAddress())).append(",\"conectado\":").append(c).append('}');
            }
        } catch (Exception e) { /* sem Bluetooth */ }
        return b.append(']').toString();
    }

    static String q(String s) {
        if (s == null) return "null";
        StringBuilder b = new StringBuilder("\"");
        for (char ch : s.toCharArray()) {
            if (ch == '"' || ch == '\\') b.append('\\').append(ch);
            else if (ch < 32) b.append(' ');
            else b.append(ch);
        }
        return b.append('"').toString();
    }
}
