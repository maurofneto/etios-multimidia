package app.etios.central;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/**
 * 0.22: resumo da direção de uma viagem, calculado na central com a velocidade do OBD (cerca de 1 leitura por segundo ou mais).
 * Tudo em memória; só o resumo sai, no fim da viagem, pela mesma fila do envio. Manobrista e Convidado não geram resumo.
 */
public class Direcao {
    static final double FREADA = 3.5, ARRANCADA = 3.0;   // m/s², sustentadas em 2 leituras seguidas
    static final double GIRO_ALTO = 3500;                  // rpm
    static final int MAX_EVENTOS = 60;

    final String id;
    long inicio = 0, fim = 0, tAnt = 0;
    double vAnt = -1, km = 0, vmax = 0, somaV = 0, tMov = 0, giroAlto = 0, parado = 0, acima110 = 0;
    double litros0 = -1, litros1 = -1;
    int freadas = 0, arrancadas = 0, amostras = 0, rapidas = 0, seqF = 0, seqA = 0;
    boolean desligado = false;
    final Map<String, Double> tempoPerfil = new LinkedHashMap<String, Double>();
    final Map<String, String> nomePerfil = new LinkedHashMap<String, String>();
    final List<String> eventos = new ArrayList<String>();

    public Direcao(String id) { this.id = id; }

    /** Uma leitura. t em ms; v em km/h; rpm; lat/lon do GPS (null se não houver). */
    public synchronized void amostra(long t, Double v, Double rpm, Double lat, Double lon, String perfil, String nome, boolean coleta, double litros) {
        if (!coleta) desligado = true;
        if (v == null) return;
        if (inicio == 0) inicio = t;
        if (litros0 < 0) litros0 = litros;
        litros1 = litros;
        String p = perfil == null || perfil.length() == 0 ? "?" : perfil;
        if (nome != null && nome.length() > 0) nomePerfil.put(p, nome);
        double dt = tAnt > 0 ? (t - tAnt) / 1000.0 : 0;
        if (dt > 0 && dt <= 10) {
            km += v * dt / 3600.0;
            Double tp = tempoPerfil.get(p);
            tempoPerfil.put(p, (tp == null ? 0 : tp) + dt);
            if (rpm != null && rpm > GIRO_ALTO) giroAlto += dt;
            if (v < 1 && rpm != null && rpm > 300) parado += dt;
            if (v > 110) acima110 += dt;
            if (v > 3) { somaV += v * dt; tMov += dt; }
        }
        amostras++;
        if (dt > 0 && dt <= 2 && vAnt >= 0) {
            rapidas++;
            double a = (v - vAnt) / 3.6 / dt;
            seqF = a <= -FREADA ? seqF + 1 : 0;
            seqA = a >= ARRANCADA ? seqA + 1 : 0;
            boolean semPosicao = p.equals("manob") || p.equals("conv");
            if (seqF == 2) { freadas++; evento(t, "freada", semPosicao ? null : lat, semPosicao ? null : lon); }
            if (seqA == 2) { arrancadas++; evento(t, "arrancada", semPosicao ? null : lat, semPosicao ? null : lon); }
        } else {
            seqF = 0; seqA = 0;   // intervalo maior que 2 s não gera evento
        }
        if (v > vmax) vmax = v;
        tAnt = t; vAnt = v; fim = t;
    }

    void evento(long t, String tipo, Double lat, Double lon) {
        if (eventos.size() >= MAX_EVENTOS) return;
        eventos.add("{\"t\":" + t / 1000 + ",\"tipo\":\"" + tipo + "\",\"lat\":" + n(lat, 5) + ",\"lon\":" + n(lon, 5) + "}");
    }

    static String n(Double v, int casas) {
        return v == null || v.isNaN() || v.isInfinite() ? "null" : String.format(Locale.US, "%." + casas + "f", v);
    }

    static String esc(String s) {
        StringBuilder b = new StringBuilder();
        for (char c : s.toCharArray()) { if (c == '"' || c == '\\') b.append('\\'); if (c >= 32) b.append(c); }
        return b.toString();
    }

    /** O resumo em JSON, ou null quando não vale enviar (viagem curta, coleta desligada, Manobrista ou Convidado). */
    public synchronized String json() {
        if (desligado || inicio == 0 || km < 0.3) return null;
        String mot = null; double melhor = -1;
        for (Map.Entry<String, Double> e : tempoPerfil.entrySet()) if (e.getValue() > melhor) { melhor = e.getValue(); mot = e.getKey(); }
        if (mot == null || mot.equals("manob") || mot.equals("conv")) return null;
        boolean medida = amostras >= 30 && rapidas >= 0.6 * amostras;
        double l = litros1 - litros0;
        String nome = nomePerfil.get(mot);
        StringBuilder ev = new StringBuilder("[");
        if (medida) for (int i = 0; i < eventos.size(); i++) ev.append(i > 0 ? "," : "").append(eventos.get(i));
        ev.append(']');
        return "{\"id\":\"" + esc(id) + "\",\"inicio\":" + inicio / 1000 + ",\"fim\":" + fim / 1000
                + ",\"km\":" + n(km, 2) + ",\"perfil_id\":" + (mot.equals("?") ? "null" : "\"" + esc(mot) + "\"")
                + ",\"motorista\":" + (nome == null ? "null" : "\"" + esc(nome) + "\"")
                + ",\"medida\":" + medida + ",\"freadas\":" + (medida ? String.valueOf(freadas) : "null")
                + ",\"arrancadas\":" + (medida ? String.valueOf(arrancadas) : "null")
                + ",\"giro_alto_s\":" + Math.round(giroAlto) + ",\"parado_ligado_s\":" + Math.round(parado)
                + ",\"vmax\":" + Math.round(vmax) + ",\"vmedia\":" + (tMov > 0 ? String.valueOf(Math.round(somaV / tMov)) : "null")
                + ",\"kml\":" + (l > 0.05 ? n(km / l, 1) : "null") + ",\"seg_acima_110\":" + Math.round(acima110)
                + ",\"eventos\":" + ev + "}";
    }
}
