package app.etios.central;

import java.net.URLDecoder;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * 0.26: entende links de endereço (geo:, google.navigation:, Google Maps, Waze) e devolve
 * o destino: {nome, lat, lon} com coordenadas, ou {texto, null, null} para buscar no mapa.
 * Java puro, sem Android, para ter teste.
 */
public final class LinkMapa {
    private LinkMapa() { }

    static final Pattern COORD = Pattern.compile("^\\s*(-?\\d{1,3}(?:\\.\\d+)?)\\s*,\\s*(-?\\d{1,3}(?:\\.\\d+)?)\\s*(?:\\((.*)\\))?\\s*$");
    static final Pattern ARROBA = Pattern.compile("@(-?\\d{1,3}\\.\\d+),(-?\\d{1,3}\\.\\d+)");

    public static String[] le(String link) {
        if (link == null) return null;
        String s = link.trim();
        if (s.isEmpty()) return null;
        String low = s.toLowerCase();
        if (low.startsWith("geo:")) {
            String resto = s.substring(4);
            int q = resto.indexOf('?');
            String pos = q >= 0 ? resto.substring(0, q) : resto;
            String qs = q >= 0 ? resto.substring(q + 1) : "";
            String alvo = param(qs, "q");
            if (alvo != null) { String[] r = deTexto(alvo); if (r != null) return r; }
            String[] r = coord(pos.split(";")[0], "Local recebido");
            if (r != null && !(num(r[1]) == 0 && num(r[2]) == 0)) return r;
            return null;
        }
        if (low.startsWith("google.navigation:")) {
            String qs = s.substring(18);
            String alvo = param(qs, "q");
            if (alvo == null) alvo = param(qs, "ll");
            return alvo == null ? null : deTexto(alvo);
        }
        if (low.startsWith("http://") || low.startsWith("https://")) {
            int q = s.indexOf('?');
            String caminho = q >= 0 ? s.substring(0, q) : s;
            String qs = q >= 0 ? s.substring(q + 1) : "";
            int h = qs.indexOf('#');
            if (h >= 0) qs = qs.substring(0, h);
            boolean waze = low.contains("waze.com");
            boolean google = low.contains("google.") || low.contains("goo.gl");
            if (!waze && !google) return null;
            String[] nomes = waze ? new String[]{"ll", "q"} : new String[]{"daddr", "destination", "q", "query", "ll"};
            for (String n : nomes) {
                String v = param(qs, n);
                if (v != null) { String[] r = deTexto(v); if (r != null) return r; }
            }
            Matcher m = ARROBA.matcher(caminho);
            String nomeLugar = segmentoApos(caminho, "/place/");
            if (m.find()) return new String[]{nomeLugar != null ? nomeLugar : "Local recebido", m.group(1), m.group(2)};
            if (nomeLugar != null) return new String[]{nomeLugar, null, null};
            String dir = ultimoSegmentoApos(caminho, "/dir/");
            if (dir != null) return deTexto(dir);
        }
        return null;
    }

    static String[] deTexto(String v) {
        if (v == null) return null;
        String t = v.trim();
        if (t.isEmpty()) return null;
        String[] c = coord(t, null);
        if (c != null) return c;
        return new String[]{t, null, null};
    }

    static String[] coord(String t, String nomePadrao) {
        Matcher m = COORD.matcher(t);
        if (!m.matches()) return null;
        double la = num(m.group(1)), lo = num(m.group(2));
        if (la < -90 || la > 90 || lo < -180 || lo > 180) return null;
        String nome = m.group(3) != null && m.group(3).trim().length() > 0 ? m.group(3).trim() : (nomePadrao != null ? nomePadrao : "Local recebido");
        return new String[]{nome, m.group(1), m.group(2)};
    }

    static double num(String s) { try { return Double.parseDouble(s); } catch (Exception e) { return Double.NaN; } }

    static String param(String qs, String nome) {
        if (qs == null || qs.isEmpty()) return null;
        for (String par : qs.split("&")) {
            int i = par.indexOf('=');
            String k = i >= 0 ? par.substring(0, i) : par;
            if (k.equalsIgnoreCase(nome) && i >= 0) {
                String v = dec(par.substring(i + 1));
                return v.trim().isEmpty() ? null : v;
            }
        }
        return null;
    }

    static String dec(String s) { try { return URLDecoder.decode(s, "UTF-8"); } catch (Exception e) { return s; } }

    static String segmentoApos(String caminho, String marca) {
        int i = caminho.indexOf(marca);
        if (i < 0) return null;
        String r = caminho.substring(i + marca.length());
        int f = r.indexOf('/');
        if (f >= 0) r = r.substring(0, f);
        r = dec(r).trim();
        return r.isEmpty() || r.startsWith("@") ? null : r;
    }

    static String ultimoSegmentoApos(String caminho, String marca) {
        int i = caminho.indexOf(marca);
        if (i < 0) return null;
        String r = caminho.substring(i + marca.length());
        String ultimo = null;
        for (String p : r.split("/")) { String d = dec(p).trim(); if (!d.isEmpty() && !d.startsWith("@") && !d.startsWith("data=")) ultimo = d; }
        return ultimo;
    }
}
