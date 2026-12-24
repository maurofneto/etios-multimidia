import Foundation

/// Valores inventados, usados enquanto o servidor não está ligado ao app.
struct LeitorDeExemplo: LeitorDoCarro {
    let ehExemplo = true

    func lerEstado() async throws -> EstadoDoCarro {
        EstadoDoCarro(
            nome: "Etios",
            situacao: "Estacionado",
            minutosNaSituacao: 12,
            minutosDesdeALeitura: 12,
            autonomiaKm: 410,
            nivelDoTanque: 0.9,
            combustivel: .etanol,
            local: "Em casa",
            resumoDeViagens: "2 hoje, 18 km",
            resumoDeCombustivel: "8,4 km/l em média",
            saude: .ok,
            resumoDeSaude: "Tudo certo"
        )
    }
}
