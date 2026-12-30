import SwiftUI

/// A aba Mapa: onde o carro parou, a rota em andamento e a busca de um destino para enviar.
struct MapaView: View {
    let modelo: ModeloDoInicio
    let conectar: () -> Void

    private var carro: EstadoDoCarro.Posicao? { if case .parado(let p) = modelo.estado?.localizacao { p } else { nil } }

    var body: some View {
        if let destinos = modelo.destinos {
            TimelineView(.periodic(from: .now, by: 15)) { relogio in
                EnviarDestinoView(
                    modelo: destinos, acessoRecusado: modelo.erro == .recusado, rota: modelo.agora?.rota(em: max(relogio.date, .now)),
                    naAba: true, carro: carro, comandos: modelo.comandos
                )
            }
        } else {
            ContentUnavailableView {
                Label("Conecte ao carro", systemImage: "map")
            } description: {
                Text("O mapa precisa da ligação com o painel.")
            } actions: {
                Button("Conectar", action: conectar).buttonStyle(.bordered)
            }
            .background(Tema.fundo.ignoresSafeArea())
        }
    }
}
