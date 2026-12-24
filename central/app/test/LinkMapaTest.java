import app.etios.central.LinkMapa;

public class LinkMapaTest {
    static int falhas = 0;
    static void ok(String link, String nome, String lat, String lon) {
        String[] r = LinkMapa.le(link);
        boolean bom = r != null && nome.equals(r[0]) && (lat == null ? r[1] == null : lat.equals(r[1])) && (lon == null ? r[2] == null : lon.equals(r[2]));
        if (!bom) { falhas++; System.out.println("FALHOU: " + link + " -> " + (r == null ? "null" : r[0] + " | " + r[1] + " | " + r[2])); }
    }
    static void nada(String link) { if (LinkMapa.le(link) != null) { falhas++; System.out.println("FALHOU (devia ser nulo): " + link); } }
    public static void main(String[] a) {
        ok("geo:-23.55,-46.63", "Local recebido", "-23.55", "-46.63");
        ok("geo:0,0?q=-23.5,-46.6(Padaria Boa)", "Padaria Boa", "-23.5", "-46.6");
        ok("geo:0,0?q=Av.+Paulista%2C+1000", "Av. Paulista, 1000", null, null);
        ok("google.navigation:q=Rua+Augusta+500", "Rua Augusta 500", null, null);
        ok("google.navigation:q=-22.9,-43.2", "Local recebido", "-22.9", "-43.2");
        ok("https://maps.google.com/?q=-23.1,-46.2", "Local recebido", "-23.1", "-46.2");
        ok("https://www.google.com/maps/place/Parque+Ibirapuera/@-10.1234,-50.5678,15z/data=!3m1", "Parque Ibirapuera", "-10.1234", "-50.5678");
        ok("https://www.google.com/maps/dir/?api=1&destination=Shopping+Eldorado", "Shopping Eldorado", null, null);
        ok("https://www.google.com/maps/dir/Casa/Aeroporto+de+Congonhas/", "Aeroporto de Congonhas", null, null);
        ok("https://waze.com/ul?ll=-23.6,-46.7&navigate=yes", "Local recebido", "-23.6", "-46.7");
        ok("https://www.google.com/maps/search/?api=1&query=posto+shell", "posto shell", null, null);
        nada("geo:0,0");
        nada("https://exemplo.com/?q=oi");
        nada("geo:999,10");
        nada("");
        nada(null);
        if (falhas > 0) { System.out.println(falhas + " falha(s)"); System.exit(1); }
        System.out.println("LinkMapa: todos os casos passaram");
    }
}
