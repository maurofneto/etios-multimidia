import Foundation

/// Fonte de leitura do estado do carro. O app só consulta, nunca envia comandos.
protocol LeitorDoCarro: Sendable {
    /// Quando verdadeiro, a tela avisa que os números não são reais.
    var ehExemplo: Bool { get }
    func lerEstado() async throws -> EstadoDoCarro
}
