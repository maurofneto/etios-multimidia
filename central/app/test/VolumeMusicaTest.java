package app.etios.central;

public class VolumeMusicaTest {
    static void c(int esperado, int veio, String caso) {
        if (esperado != veio) throw new AssertionError(caso + ": esperava " + esperado + ", veio " + veio);
    }
    public static void main(String[] a) {
        VolumeMusica v = new VolumeMusica();
        c(-1, v.aoReiniciar(0), "reiniciar sem volume conhecido");
        v.guarda(14);
        c(14, v.aoDevolver(0), "microfone zerou a música");
        c(14, v.aoConferir(0), "central zerou de novo");
        c(-1, v.aoConferir(9), "volume mexido à mão depois");
        c(-1, v.aoConferir(14), "já voltou");
        v.guarda(14);
        c(-1, v.aoDevolver(14), "fala sem queda");
        c(-1, v.aoConferir(0), "mudo à mão depois da fala");
        v.guarda(0);
        c(-1, v.aoDevolver(0), "já estava no zero");
        c(14, v.aoReiniciar(0), "reiniciar tira do zero");
        c(-1, v.aoReiniciar(5), "reiniciar não mexe em volume baixo escolhido");
        System.out.println("volume da música: ok");
    }
}
