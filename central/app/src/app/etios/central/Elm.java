package app.etios.central;

/** Parser das respostas do ELM327 (modo 01). Java puro, sem Android, para testar fora do aparelho. */
public final class Elm {
    private Elm() {}

    /** Limpa a resposta: tira prompt '>', eco, espaços e linhas "SEARCHING...". */
    public static String limpa(String r) {
        if (r == null) return "";
        StringBuilder sb = new StringBuilder();
        for (String linha : r.replace('\r', '\n').split("\n")) {
            String l = linha.trim().toUpperCase();
            if (l.length() == 0 || l.startsWith("SEARCHING") || l.startsWith("BUS INIT")) continue;
            if (l.startsWith(">")) l = l.substring(1).trim();
            sb.append(l.replace(" ", "")).append('\n');
        }
        return sb.toString().trim();
    }

    /** Respostas de erro conhecidas do ELM327. */
    public static boolean erro(String limpo) {
        String s = limpo.replace("\n", "");
        return s.length() == 0 || s.contains("NODATA") || s.contains("ERROR") || s.contains("UNABLETOCONNECT")
                || s.contains("STOPPED") || s.contains("?") || s.contains("BUFFERFULL") || s.contains("CANERROR");
    }

    /**
     * Acha os bytes de dados da resposta ao PID (ex.: pid "0C" procura "410C").
     * Aceita resposta com eco do comando e várias ECUs (usa a primeira).
     */
    public static int[] bytes(String resposta, String pid) {
        String limpo = limpa(resposta);
        if (erro(limpo)) return null;
        String alvo = "41" + pid.toUpperCase();
        for (String l : limpo.split("\n")) {
            int i = l.indexOf(alvo);
            if (i < 0) continue;
            String dados = l.substring(i + alvo.length());
            int n = dados.length() / 2;
            if (n == 0) return null;
            int[] b = new int[n];
            try {
                for (int k = 0; k < n; k++) b[k] = Integer.parseInt(dados.substring(2 * k, 2 * k + 2), 16);
            } catch (NumberFormatException e) {
                return null;
            }
            return b;
        }
        return null;
    }

    /** Converte a resposta do PID no valor físico. Devolve null se não houver dado. */
    public static Double valor(String pid, String resposta) {
        int[] b = bytes(resposta, pid);
        if (b == null) return null;
        String p = pid.toUpperCase();
        try {
            if (p.equals("0C")) return (256.0 * b[0] + b[1]) / 4.0;        // RPM
            if (p.equals("0D")) return (double) b[0];                     // km/h
            if (p.equals("05") || p.equals("0F")) return b[0] - 40.0;     // °C
            if (p.equals("2F") || p.equals("52") || p.equals("04") || p.equals("11")) return b[0] * 100.0 / 255.0; // %
            if (p.equals("10")) return (256.0 * b[0] + b[1]) / 100.0;     // MAF g/s
            if (p.equals("42")) return (256.0 * b[0] + b[1]) / 1000.0;    // V
            if (p.equals("0B") || p.equals("33")) return (double) b[0];  // kPa
            if (p.equals("46")) return b[0] - 40.0;                       // °C ambiente
            if (p.equals("06") || p.equals("07")) return (b[0] - 128) * 100.0 / 128.0; // ajuste de mistura %
            if (p.equals("0E")) return b[0] / 2.0 - 64.0;                 // avanço de ignição °
            if (p.equals("1F") || p.equals("21") || p.equals("31")) return 256.0 * b[0] + b[1]; // s / km
            if (p.equals("14") || p.equals("15")) return b[0] / 200.0;    // sonda O2 V
        } catch (ArrayIndexOutOfBoundsException e) {
            return null;
        }
        return null;
    }

    /** Tensão pelo comando ATRV, ex.: "12.6V". */
    public static Double tensaoAtrv(String resposta) {
        String s = limpa(resposta).replace("V", "").replace("\n", "");
        try {
            double v = Double.parseDouble(s);
            return v > 5 && v < 20 ? v : null;
        } catch (NumberFormatException e) {
            return null;
        }
    }

    /**
     * Litros por segundo a partir do MAF (g/s) e da % de etanol na mistura.
     * Razão ar/combustível e densidade interpoladas entre gasolina (14,7; 0,745 kg/L) e etanol (9,0; 0,789 kg/L).
     */
    public static double litrosPorSegundo(double mafGs, double etanolPct) {
        double e = Math.max(0, Math.min(100, etanolPct)) / 100.0;
        double afr = 14.7 * (1 - e) + 9.0 * e;
        double dens = 0.745 * (1 - e) + 0.789 * e;
        return (mafGs / afr) / (dens * 1000.0);
    }

    /**
     * Códigos de falha das respostas aos modos 03 (gravados) e 07 (pendentes): "P0133", "C0035"...
     * CAN: depois do 43/47 vem a quantidade de códigos e então 2 bytes por código, em uma ou várias linhas
     * (multiquadro, com prefixos "0:", "1:"). Protocolos antigos: 3 códigos por linha, completando com 0000.
     */
    public static java.util.List<String> dtcs(String resposta, String modo) {
        java.util.List<String> out = new java.util.ArrayList<String>();
        String limpo = limpa(resposta);
        if (erro(limpo)) return out;
        String eco = "0" + (modo.equals("47") ? "7" : modo.equals("43") ? "3" : modo.substring(1));
        StringBuilder junto = new StringBuilder();
        for (String l : limpo.split("\n")) {
            if (l.equals(eco)) continue;
            int c = l.indexOf(':');
            if (c >= 0 && c <= 2) l = l.substring(c + 1);
            else if (l.length() == 3 && l.matches("[0-9A-F]{3}")) continue; // tamanho do multiquadro
            junto.append(l);
        }
        String d = junto.toString();
        int i = d.indexOf(modo);
        if (i < 0) return out;
        int[] b = new int[(d.length() - i - 2) / 2];
        try {
            for (int k = 0; k < b.length; k++) b[k] = Integer.parseInt(d.substring(i + 2 + 2 * k, i + 4 + 2 * k), 16);
        } catch (NumberFormatException e) { return out; }
        int ini = 0, fim = b.length;
        // CAN: o 1º byte é a quantidade e o que sobra depois dos códigos é só enchimento (00).
        if (b.length >= 1 && b[0] * 2 <= b.length - 1) {
            boolean resto = true;
            for (int k = 1 + b[0] * 2; k < b.length; k++) if (b[k] != 0) resto = false;
            if (resto) { fim = 1 + b[0] * 2; ini = 1; }
        }
        for (int k = ini; k + 1 < fim; k += 2) {
            if (b[k] == 0 && b[k + 1] == 0) continue;
            String cod = codigo(b[k], b[k + 1]);
            if (!out.contains(cod)) out.add(cod);
        }
        return out;
    }

    /** Dois bytes em código de falha: 2 bits da letra, 2 do 1º dígito e 3 dígitos hexadecimais. */
    public static String codigo(int a, int b) {
        char letra = "PCBU".charAt((a >> 6) & 3);
        return String.format("%c%d%X%X%X", letra, (a >> 4) & 3, a & 15, (b >> 4) & 15, b & 15);
    }

    /** Modo 01 PID 01: luz de injeção acesa e quantos códigos há. {acesa(0/1), quantidade} ou null. */
    public static int[] mil(String resposta) {
        int[] b = bytes(resposta, "01");
        if (b == null || b.length < 1) return null;
        return new int[]{(b[0] & 0x80) != 0 ? 1 : 0, b[0] & 0x7F};
    }
}
