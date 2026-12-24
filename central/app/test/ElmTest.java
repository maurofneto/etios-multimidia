import app.etios.central.Elm;

/** Testes do parser do ELM327 com respostas reais de exemplo. Roda com: java -cp out ElmTest */
public class ElmTest {
    static int falhas = 0, total = 0;

    static void igual(String nome, Double esperado, Double obtido) {
        total++;
        boolean ok = esperado == null ? obtido == null : obtido != null && Math.abs(esperado - obtido) < 0.01;
        if (!ok) { falhas++; System.out.println("FALHOU " + nome + ": esperado " + esperado + ", veio " + obtido); }
    }

    static void texto(String nome, String esperado, String obtido) {
        total++;
        if (!esperado.equals(obtido)) { falhas++; System.out.println("FALHOU " + nome + ": esperado " + esperado + ", veio " + obtido); }
    }

    static String m(int[] v) { return v == null ? "null" : v[0] + "," + v[1]; }

    public static void main(String[] a) {
        igual("rpm simples", 1726.0, Elm.valor("0C", "41 0C 1A F8 \r\r>"));
        igual("rpm com eco", 1726.0, Elm.valor("0C", "010C\r41 0C 1A F8\r\r>"));
        igual("rpm sem espacos", 1726.0, Elm.valor("0C", "410C1AF8\r>"));
        igual("rpm com searching", 800.0, Elm.valor("0C", "SEARCHING...\r41 0C 0C 80\r\r>"));
        igual("velocidade", 60.0, Elm.valor("0D", "41 0D 3C\r>"));
        igual("temperatura", 90.0, Elm.valor("05", "41 05 82\r>"));
        igual("tanque", 50.2, Elm.valor("2F", "41 2F 80\r>"));
        igual("etanol", 43.53, Elm.valor("52", "41 52 6F\r>"));
        igual("maf", 6.55, Elm.valor("10", "41 10 02 8F\r>"));
        igual("tensao modulo", 13.9, Elm.valor("42", "41 42 36 4C\r>"));
        igual("carga", 31.37, Elm.valor("04", "41 04 50\r>"));
        igual("no data", null, Elm.valor("2F", "NO DATA\r\r>"));
        igual("erro", null, Elm.valor("0C", "CAN ERROR\r>"));
        igual("unable", null, Elm.valor("0C", "UNABLE TO CONNECT\r>"));
        igual("pergunta", null, Elm.valor("0C", "?\r>"));
        igual("vazio", null, Elm.valor("0C", ""));
        igual("pid errado", null, Elm.valor("0D", "41 0C 1A F8\r>"));
        igual("bytes faltando", null, Elm.valor("0C", "41 0C 1A\r>"));
        igual("duas ecus", 1726.0, Elm.valor("0C", "41 0C 1A F8\r41 0C 1B 00\r>"));
        igual("atrv", 12.6, Elm.tensaoAtrv("12.6V\r>"));
        igual("atrv lixo", null, Elm.tensaoAtrv("?\r>"));
        // 10 g/s de ar com gasolina pura: 10/14.7/745 L/s
        igual("consumo gasolina", 10 / 14.7 / 745.0 * 1e6, Elm.litrosPorSegundo(10, 0) * 1e6);
        igual("consumo etanol puro", 10 / 9.0 / 789.0 * 1e6, Elm.litrosPorSegundo(10, 100) * 1e6);
        texto("dtc can 1", "[P0133]", Elm.dtcs("43 01 01 33\r>", "43").toString());
        texto("dtc can 2", "[P0133, P0420]", Elm.dtcs("43 02 01 33 04 20\r>", "43").toString());
        texto("dtc can nenhum", "[]", Elm.dtcs("43 00\r>", "43").toString());
        texto("dtc antigo", "[P0133, C0035]", Elm.dtcs("43 01 33 40 35 00 00\r>", "43").toString());
        texto("dtc multiquadro", "[P0133, P0420, P0171, U0100]", Elm.dtcs("00A\r0: 43 04 01 33 04 20\r1: 01 71 C1 00 00 00 00\r>", "43").toString());
        texto("dtc pendente", "[P0300]", Elm.dtcs("0107\r47 01 03 00\r>", "47").toString());
        texto("dtc no data", "[]", Elm.dtcs("NO DATA\r>", "43").toString());
        texto("dtc B", "[B1234]", Elm.codigo(0x92, 0x34) == null ? "" : "[" + Elm.codigo(0x92, 0x34) + "]");
        texto("mil acesa", "1,2", m(Elm.mil("41 01 82 07 E5 00\r>")));
        texto("mil apagada", "0,0", m(Elm.mil("41 01 00 07 E5 00\r>")));
        System.out.println(falhas == 0 ? "OK: " + total + " testes" : falhas + " de " + total + " falharam");
        System.exit(falhas == 0 ? 0 : 1);
    }
}
