import Foundation
import Observation

/// Comandos dos atalhos e da Tela do carro. Só saem depois do toque em "Enviar para a central".
@MainActor @Observable
final class ModeloDeComandos {
    /// O último comando que a pessoa enviou e o que aconteceu com ele.
    private(set) var ultimo: (cmd: Comando, envio: ModeloDaConversa.EnvioDeComando)?

    @ObservationIgnored private let cliente: ClienteDeComandos
    @ObservationIgnored private let consulta: Duration
    /// Guardado quando não se sabe se chegou: a nova tentativa repete o mesmo pedido.
    @ObservationIgnored private var incerto: PedidoDeComando?
    @ObservationIgnored private var encerrado = false

    init(endereco: EnderecoDoPainel, configuracao: URLSessionConfiguration, consulta: Duration = .seconds(2)) {
        cliente = ClienteDeComandos(endereco: endereco, configuracao: configuracao)
        self.consulta = consulta
    }

    var ocupado: Bool { ultimo?.envio == .enviando || ultimo?.envio == .aguardando }

    func enviar(_ cmd: Comando) async {
        guard !ocupado, !encerrado else { return }
        ultimo = (cmd, .enviando)
        // Tarefa própria: trocar de tela não cancela o envio nem o acompanhamento.
        await Task {
            let pedido = incerto?.cmd == cmd ? incerto! : PedidoDeComando(cmd: cmd)
            incerto = nil
            do {
                let enviado = try await cliente.enviar(pedido)
                marcar(cmd, enviado.estado == .aguardando ? .aguardando : .terminou(enviado.estado))
                marcar(cmd, .terminou(await cliente.acompanhar(enviado, consulta: consulta)))
            } catch {
                let erro = error as? ErroDoEnvio ?? .semResposta(.foraDoAr)
                if case .semResposta = erro { incerto = pedido }
                marcar(cmd, .problema(erro.mensagemDoComando))
            }
        }.value
    }

    private func marcar(_ cmd: Comando, _ envio: ModeloDaConversa.EnvioDeComando) {
        if !encerrado { ultimo = (cmd, envio) }
    }

    func encerrar() {
        encerrado = true
        cliente.encerrar()
    }
}
