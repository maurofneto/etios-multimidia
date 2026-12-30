import Foundation
import Observation

/// Resposta de `/v3/agora`: a rota e a música que estão na tela do carro. Não vai para arquivo, log nem IA.
struct AgoraNoCarro: Decodable, Equatable, Sendable {
    struct Rota: Decodable, Equatable, Sendable {
        var destino: String?
        /// Uma parada antes do destino. Km e chegada são os do destino.
        var parada: String?
        var km_total: Double?
        var km_faltam: Double?
        var chegada: Double?

        /// De 0 a 1. Uma rota recalculada pode ficar maior que a primeira.
        var percorrido: Double? {
            guard let km_total, let km_faltam, km_total > 0 else { return nil }
            return min(1, max(0, 1 - km_faltam / km_total))
        }
    }

    struct Musica: Decodable, Equatable, Sendable {
        var titulo: String?
        var artista: String?
        var tocando: Bool?
        var duracao_s: Double?
        var posicao_s: Double?
    }

    var agora: Double?
    var lido: Double?
    var rota: Rota?
    var musica: Musica?
}

@MainActor @Observable
final class ModeloDoAgora {
    private(set) var dados: AgoraNoCarro?
    /// Quando o painel mediu, no relógio do iPhone.
    private(set) var medidoEm = Date.distantPast
    @ObservationIgnored private let cliente: ClienteDoPainel
    @ObservationIgnored private var encerrado = false
    /// O servidor já esconde o que tem mais de 60 s. A folga cobre uma leitura que falhou.
    private static let validade: TimeInterval = 90

    init(endereco: EnderecoDoPainel, configuracao: URLSessionConfiguration) {
        cliente = ClienteDoPainel(endereco: endereco, configuracao: configuracao)
    }

    func rota(em agora: Date) -> AgoraNoCarro.Rota? { vale(agora) ? dados?.rota : nil }

    func musica(em agora: Date) -> AgoraNoCarro.Musica? {
        guard vale(agora), let m = dados?.musica, m.titulo?.isEmpty == false else { return nil }
        return m
    }

    /// Entre uma leitura e outra a música continua.
    func posicao(em agora: Date) -> Double? {
        guard let m = dados?.musica, let posicao = m.posicao_s else { return nil }
        let andou = m.tocando == true ? max(0, agora.timeIntervalSince(medidoEm)) : 0
        return min(posicao + andou, m.duracao_s ?? .infinity)
    }

    private func vale(_ agora: Date) -> Bool { agora.timeIntervalSince(medidoEm) < Self.validade }

    func atualizar(recebidaEm agoraLocal: @autoclosure () -> Date = .now) async {
        do {
            let novo = try await cliente.ler(.agora, como: AgoraNoCarro.self)
            guard !encerrado else { return }
            // A idade vem do relógio do servidor, que pode diferir do relógio do iPhone.
            let idade = novo.agora.flatMap { a in novo.lido.map { max(0, a - $0) } } ?? 0
            (dados, medidoEm) = (novo, agoraLocal().addingTimeInterval(-idade))
        } catch {
            // Painel sem a rota ou acesso tirado: os cartões somem, sem erro na tela.
            if !encerrado, error as? ErroDoPainel == .recusado { dados = nil }
        }
    }

    func encerrar() {
        encerrado = true
        dados = nil
        cliente.encerrar()
    }
}
