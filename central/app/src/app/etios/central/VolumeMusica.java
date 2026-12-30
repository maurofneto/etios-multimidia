package app.etios.central;

/** Decide a volta do volume da música depois de fala ou microfone. Sem Android, para dar para testar. */
class VolumeMusica {
    private int antes = -1;       // volume lido antes de abaixar ou abrir o microfone
    private int bom = -1;         // último volume acima de zero, para o "Reiniciar áudio"
    private boolean corrigiu = false;

    /** Chamar antes de pedir o foco ou ligar o microfone. */
    void guarda(int v) { antes = v; corrigiu = false; if (v > 0) bom = v; }
    int antes() { return antes; }

    /** Ao devolver o foco: volume a repor, ou -1 se não caiu. */
    int aoDevolver(int v) {
        corrigiu = antes > 0 && v < antes;
        return corrigiu ? antes : -1;
    }
    /** Pouco depois: só insiste se a central zerou de novo o que acabou de ser reposto. Volume mexido à mão fica como está. */
    int aoConferir(int v) { return corrigiu && v == 0 ? antes : -1; }
    /** "Reiniciar áudio": tira a música do zero, mesmo que a queda seja antiga. */
    int aoReiniciar(int v) { return v == 0 && bom > 0 ? bom : -1; }
}
