package app.etios.central;

public class NomeMusicaTest {
    static void c(boolean esperado, String pedido, String tocando) {
        if (NomeMusica.combina(pedido, tocando) != esperado) throw new AssertionError(pedido + " x " + tocando);
    }
    public static void main(String[] a) {
        c(true, "Evidências", "Evidencias - Ao Vivo Chitãozinho & Xororó");
        c(true, "evidências do Chitãozinho", "Evidências Chitãozinho & Xororó");
        c(true, "Ai se eu te pego", "Ai Se Eu Te Pego Michel Teló");
        c(false, "Evidências", "Boate Azul Bruno & Marrone");
        c(false, "Evidências", "");
        c(false, "", "Evidências");
        System.out.println("nome da música: ok");
    }
}
