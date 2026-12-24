import Foundation

/// Fonte de leitura do estado do carro. Aqui o app só consulta, nunca envia comandos.
protocol LeitorDoCarro: Sendable {
    /// Última leitura real guardada neste aparelho, se houver.
    func ultimoConhecido() async -> EstadoDoCarro?
    /// `completo` pede também as partes que mudam devagar.
    func lerEstado(completo: Bool) async throws -> EstadoDoCarro
}
