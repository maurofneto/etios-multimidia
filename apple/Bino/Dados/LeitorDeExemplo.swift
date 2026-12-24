import Foundation

/// Valores inventados, usados só enquanto não há endereço do carro salvo.
struct LeitorDeExemplo: LeitorDoCarro {
    func ultimoConhecido() async -> EstadoDoCarro? { nil }

    func lerEstado(completo: Bool) async throws -> EstadoDoCarro {
        let agora = Date.now
        return EstadoDoCarro(
            leituraEm: agora.addingTimeInterval(-12 * 60),
            velocidade: 0,
            nivelDoTanque: 0.9,
            autonomiaKm: 410,
            faixaKm: 350...470,
            kmPorLitro: 8.4,
            combustivel: .etanol,
            viagens: [.init(inicio: agora, km: 11), .init(inicio: agora, km: 7)],
            manutencao: Manutencao(itens: [.init(nome: "Troca de óleo e filtro", status: .ok, faltaKm: 4000)])
        )
    }
}
