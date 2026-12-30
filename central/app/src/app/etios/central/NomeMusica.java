package app.etios.central;

import java.text.Normalizer;

/** Compara o que a pessoa pediu com a música que está tocando. Sem Android, para testar no computador. */
final class NomeMusica {
    private NomeMusica() {}

    /** Verdadeiro se pelo menos 60% das palavras do pedido estão no título ou no artista. */
    static boolean combina(String pedido, String tocando) {
        String t = " " + simples(tocando) + " ";
        int n = 0, ok = 0;
        for (String p : simples(pedido).split(" ")) {
            if (p.length() < 2 || p.matches("d[aeo]s?|the|by|um|uma|os|as")) continue;
            n++;
            if (t.contains(" " + p + " ")) ok++;
        }
        return n == 0 ? t.contains(" " + simples(pedido) + " ") && !simples(pedido).isEmpty() : ok * 10 >= n * 6;
    }

    static String simples(String s) {
        return s == null ? "" : Normalizer.normalize(s, Normalizer.Form.NFD).replaceAll("\\p{M}", "").toLowerCase().replaceAll("[^a-z0-9]+", " ").trim();
    }
}
