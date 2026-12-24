import SwiftUI

/// A aba Viagens. No exemplo não há painel, então mostra só o convite para conectar.
struct ViagensView: View {
    let modelo: ModeloDoInicio

    var body: some View {
        NavigationStack {
            if let direcao = modelo.direcao {
                DirecaoView(modelo: direcao, acessoRecusado: modelo.erro == .recusado, soMeus: modelo.soMeus, eu: modelo.perfil?.nomeLimpo)
            } else {
                SemLigacao(titulo: "Viagens")
            }
        }
    }
}
