import CryptoKit
import Foundation

/// Abastecimentos que ainda não chegaram ao servidor. Um arquivo por servidor: conectar de novo ao
/// mesmo carro continua a fila, e o que é de um carro nunca vai para outro.
struct ArquivoDosGuardados: Sendable {
    let url: URL

    init(ao lado: ArquivoDaUltimaLeitura, de endereco: EnderecoDoPainel) {
        let base = lado.url.deletingPathExtension()
        url = base.deletingLastPathComponent().appending(path: "\(base.lastPathComponent)-abastecimentos-\(Self.marca(de: endereco)).json")
    }

    /// Diz qual é o servidor sem guardar o nome dele.
    static func marca(de endereco: EnderecoDoPainel) -> String {
        SHA256.hash(data: Data(endereco.servidor.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    /// Nulo quando há arquivo e ele não abriu: gravar por cima perderia a fila.
    func ler() -> [AbastecimentoGuardado]? {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        return (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode([AbastecimentoGuardado].self, from: $0) }
    }

    func gravar(_ fila: [AbastecimentoGuardado]) throws {
        if fila.isEmpty { return apagar() }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(fila).write(to: url, options: [.atomic, .completeFileProtection])
        var destino = url
        var valores = URLResourceValues()
        valores.isExcludedFromBackup = true
        try? destino.setResourceValues(valores)
    }

    func apagar() { try? FileManager.default.removeItem(at: url) }
}
