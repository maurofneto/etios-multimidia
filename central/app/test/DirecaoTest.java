import app.etios.central.Direcao;

public class DirecaoTest {
    static void ok(boolean c, String m) { if (!c) throw new RuntimeException("falhou: " + m); System.out.println("ok " + m); }
    public static void main(String[] a) {
        Direcao d = new Direcao("t1"); long t = 1000000;
        // acelera suave até 60, freia forte (2 leituras de -15 km/h/s ~ -4,2 m/s²), segue
        double v = 0;
        for (int i = 0; i < 60; i++) { v = Math.min(60, v + 2); d.amostra(t, v, 2000.0, -10.0, -20.0, "p1", "Dono", true, i * 0.01); t += 1000; }
        d.amostra(t, 45.0, 1500.0, -10.0, -20.0, "p1", "Dono", true, 0.6); t += 1000;
        d.amostra(t, 30.0, 1200.0, -10.0, -20.0, "p1", "Dono", true, 0.61); t += 1000;
        d.amostra(t, 15.0, 1000.0, -10.0, -20.0, "p1", "Dono", true, 0.62); t += 1000;
        for (int i = 0; i < 30; i++) { d.amostra(t, 40.0, 2000.0, -10.0, -20.0, "p1", "Dono", true, 0.63 + i * 0.01); t += 1000; }
        String j = d.json();
        System.out.println(j);
        ok(j != null && j.contains("\"freadas\":1") && j.contains("\"arrancadas\":0") && j.contains("\"medida\":true"), "uma freada forte, nenhuma arrancada");
        ok(j.contains("\"tipo\":\"freada\""), "evento com posição");
        // leituras lentas (3 s): medida=false e contagens null
        Direcao s = new Direcao("t2"); t = 0;
        for (int i = 0; i < 100; i++) { s.amostra(t, 50.0, 2000.0, null, null, "p1", "Dono", true, 0); t += 3000; }
        String js = s.json();
        ok(js.contains("\"medida\":false") && js.contains("\"freadas\":null"), "sem leitura rápida: null, nunca zero");
        // manobrista não gera resumo
        Direcao m = new Direcao("t3"); t = 0;
        for (int i = 0; i < 100; i++) { m.amostra(t, 50.0, 2000.0, 1.0, 1.0, "manob", "Manobrista", true, 0); t += 1000; }
        ok(m.json() == null, "manobrista não grava");
        // coleta desligada não gera resumo
        Direcao c = new Direcao("t4"); t = 0;
        for (int i = 0; i < 100; i++) { c.amostra(t, 50.0, 2000.0, 1.0, 1.0, "p1", "Dono", i < 50, 0); t += 1000; }
        ok(c.json() == null, "coleta desligada não grava");
    }
}
