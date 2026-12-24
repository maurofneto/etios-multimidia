import Foundation
import Observation

@MainActor @Observable
final class ModeloDaDirecao {
    private(set) var dados: Direcao?
    private(set) var erro: ErroDoPainel?
    @ObservationIgnored private let cliente: ClienteDoPainel
    @ObservationIgnored private var encerrado = false

    init(endereco: EnderecoDoPainel, configuracao: URLSessionConfiguration) {
        cliente = ClienteDoPainel(endereco: endereco, configuracao: configuracao)
    }

    /// O painel ainda não tem a rota.
    var semRota: Bool { dados == nil && erro == .recusado }

    func atualizar() async {
        do {
            let novo = try await cliente.ler(.direcao, como: Direcao.self)
            guard !encerrado else { return }
            (dados, erro) = (novo, nil)
        } catch {
            guard !encerrado, !(error is CancellationError) else { return }
            self.erro = error as? ErroDoPainel ?? .foraDoAr
        }
    }

    func encerrar() {
        encerrado = true
        cliente.encerrar()
    }
}
