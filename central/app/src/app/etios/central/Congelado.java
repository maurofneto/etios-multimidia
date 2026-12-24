package app.etios.central;

/** Detecta o adaptador "congelado": responde, mas sempre igual, com motor e carro parados enquanto o GPS anda,
 *  ou sem nenhuma mudança por muito tempo com o motor em 0 (ignição desligada e religada sem o ELM perceber). */
public class Congelado {
    static final long MESMO_MAX = 90000, GPS_MAX = 20000;
    String ultimo = null;
    long desde = 0, gpsAndando = 0;

    /** Devolve o motivo para reconectar, ou null se está tudo bem. */
    public String confere(String bruto, Double rpm, Double vel, Double velGps, long agora) {
        if (!bruto.equals(ultimo)) { ultimo = bruto; desde = agora; }
        boolean parado = (rpm == null || rpm < 1) && (vel == null || vel < 1);
        if (parado && velGps != null && velGps > 15) {
            if (gpsAndando == 0) gpsAndando = agora;
            if (agora - gpsAndando > GPS_MAX) return "OBD parado com o carro andando (GPS)";
        } else {
            gpsAndando = 0;
        }
        if (parado && agora - desde > MESMO_MAX) return "OBD sem mudança há 90 s";
        return null;
    }
}
