import app.etios.central.Congelado;

/** Simula a queda do adaptador: respostas iguais com motor em 0, e motor em 0 com o GPS andando. */
public class CongeladoTest {
    public static void main(String[] a) {
        int falhas = 0;
        Congelado c = new Congelado();
        String r = null;
        for (long t = 0; t <= 95000 && r == null; t += 3000) r = c.confere("41 0C 00 00|41 0D 00", 0.0, 0.0, null, t);
        if (r == null) { falhas++; System.out.println("FALHOU: congelado parado não detectado"); } else System.out.println("ok: " + r);
        c = new Congelado(); r = null;
        for (long t = 0; t <= 30000 && r == null; t += 3000) r = c.confere("41 0C 00 00|41 0D 00", 0.0, 0.0, 40.0, t);
        if (r == null) { falhas++; System.out.println("FALHOU: GPS andando não detectado"); } else System.out.println("ok: " + r);
        c = new Congelado(); r = null;
        for (long t = 0; t <= 200000; t += 3000) { String x = c.confere("41 0C 0C 80|41 0D 00", 800.0, 0.0, 0.0, t); if (x != null) r = x; }
        if (r != null) { falhas++; System.out.println("FALHOU: marcha lenta parado virou queda: " + r); } else System.out.println("ok: marcha lenta parado segue conectado");
        c = new Congelado(); r = null;
        for (long t = 0; t <= 200000; t += 3000) { String x = c.confere("41 0C 1A F8|41 0D " + (t / 3000 % 50), 1700.0, 40.0, 40.0, t); if (x != null) r = x; }
        if (r != null) { falhas++; System.out.println("FALHOU: andando normal virou queda"); } else System.out.println("ok: andando normal segue conectado");
        System.out.println(falhas == 0 ? "4/4 ok" : falhas + " falhas");
        if (falhas > 0) System.exit(1);
    }
}
