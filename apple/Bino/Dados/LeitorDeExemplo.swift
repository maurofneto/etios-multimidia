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
            viagens: [
                .init(inicio: agora.addingTimeInterval(-3600), km: 11, fim: agora.addingTimeInterval(-2100), kmPorLitro: 8.6, custo: 5.36, velocidadeMaxima: 62),
                .init(inicio: agora.addingTimeInterval(-9000), km: 7, fim: agora.addingTimeInterval(-7900), kmPorLitro: 8.1, custo: 3.62, velocidadeMaxima: 54),
            ],
            manutencao: Manutencao(itens: [.init(nome: "Troca de óleo e filtro", status: .ok, faltaKm: 4000, cadaKm: 10000)])
        )
    }
}
