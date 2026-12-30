package app.etios.central;

import android.app.SearchManager;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.media.MediaMetadata;
import android.media.session.MediaController;
import android.media.session.MediaSessionManager;
import android.media.session.PlaybackState;
import android.os.Bundle;
import android.os.Handler;
import android.provider.MediaStore;

/**
 * 0.27: toca uma música pelo nome no Spotify da central.
 * Com o Spotify já aberto, pede direto à sessão de mídia, sem trocar de tela. Senão, abre o Spotify com a busca,
 * espera a sessão aparecer, repete o pedido nela (há versões que só mostram a busca) e volta para o painel.
 * Resultado: ok, outra (tocou outra música), parado, sem-acesso (sem acesso às notificações não dá para conferir) ou sem-app.
 */
final class Musica {
    static final String SPOTIFY = "com.spotify.music";
    interface Fim { void pronto(String estado); }

    private static int pedido = 0;   // um pedido novo cancela a conferência do anterior
    private final Context c; private final Handler h; private final String titulo, artista; private final Fim fim; private final int id;
    private final String antes; private boolean voltou, pedidoNaSessao; private int voltas = 0;

    private Musica(Context c, Handler h, String titulo, String artista, Fim fim) {
        this.c = c; this.h = h; this.titulo = titulo; this.artista = artista; this.fim = fim; this.id = ++pedido;
        MediaController s = sessao(c); this.antes = s == null ? "" : nome(s);
    }

    /** Chamar na thread da tela. */
    static void toca(Context c, Handler h, String titulo, String artista, Fim fim) {
        titulo = limpa(titulo); artista = limpa(artista);
        if (titulo.isEmpty() || c.getPackageManager().getLaunchIntentForPackage(SPOTIFY) == null) { fim.pronto("sem-app"); return; }
        new Musica(c, h, titulo, artista, fim).comeca();
    }

    private void comeca() {
        MediaController s = sessao(c);
        if (s != null) { voltou = true; pedeNaSessao(s); }
        else if (!abre()) { fim.pronto("sem-app"); return; }
        depois(2000);
    }

    private void depois(long ms) { h.postDelayed(new Runnable() { public void run() { if (id == pedido) confere(); } }, ms); }

    private void confere() {
        voltas++;
        MediaController s = sessao(c);
        boolean tocando = s != null && toca(s), certa = tocando && NomeMusica.combina(titulo, nome(s));
        if (certa) { volta(); fim.pronto("ok"); return; }
        if (s != null && !pedidoNaSessao && voltas >= 2) pedeNaSessao(s);
        if (voltas == 4 && voltou && !abriu) abre();   // a sessão ignorou o pedido: tenta abrindo o Spotify
        if (voltas < 8) { depois(1500); return; }
        volta();
        if (!Midia.permitido(c)) fim.pronto("sem-acesso");
        else fim.pronto(tocando && !nome(s).equals(antes) ? "outra" : "parado");
    }

    private void pedeNaSessao(MediaController s) {
        pedidoNaSessao = true;
        try { s.getTransportControls().playFromSearch(busca(), extras()); } catch (Exception e) { }
    }

    private boolean abriu;
    private boolean abre() {
        abriu = true; voltou = false;
        try {
            Intent i = new Intent(MediaStore.INTENT_ACTION_MEDIA_PLAY_FROM_SEARCH).setPackage(SPOTIFY).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            i.putExtras(extras()); i.putExtra(SearchManager.QUERY, busca());
            c.startActivity(i); return true;
        } catch (Exception e) { return false; }
    }

    /** Volta para o painel (o mapa não pode ficar escondido atrás do Spotify). */
    private void volta() {
        if (voltou) return;
        voltou = true;
        try { c.startActivity(new Intent(c, PainelActivity.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_REORDER_TO_FRONT)); } catch (Exception e) { }
    }

    private String busca() { return artista.isEmpty() ? titulo : titulo + " " + artista; }

    private Bundle extras() {
        Bundle b = new Bundle();
        if (artista.isEmpty()) { b.putString(MediaStore.EXTRA_MEDIA_FOCUS, "vnd.android.cursor.item/*"); return b; }
        b.putString(MediaStore.EXTRA_MEDIA_FOCUS, MediaStore.Audio.Media.ENTRY_CONTENT_TYPE);
        b.putString(MediaStore.EXTRA_MEDIA_TITLE, titulo);
        b.putString(MediaStore.EXTRA_MEDIA_ARTIST, artista);
        return b;
    }

    private static MediaController sessao(Context c) {
        try {
            MediaSessionManager m = (MediaSessionManager) c.getSystemService(Context.MEDIA_SESSION_SERVICE);
            for (MediaController mc : m.getActiveSessions(new ComponentName(c, Notificacoes.class))) if (SPOTIFY.equals(mc.getPackageName())) return mc;
        } catch (Exception e) { /* sem acesso a notificações */ }
        return null;
    }

    private static boolean toca(MediaController s) { PlaybackState p = s.getPlaybackState(); return p != null && p.getState() == PlaybackState.STATE_PLAYING; }

    private static String nome(MediaController s) {
        MediaMetadata d = s.getMetadata();
        return d == null ? "" : d.getString(MediaMetadata.METADATA_KEY_TITLE) + " " + d.getString(MediaMetadata.METADATA_KEY_ARTIST);
    }

    private static String limpa(String s) { s = s == null ? "" : s.replaceAll("\\s+", " ").trim(); return s.length() > 100 ? s.substring(0, 100) : s; }
}
