import Foundation

/// Tudo o que o iPhone manda ao Watch. Não acrescente endereço, token nem localização aqui.
struct ResumoParaWatch: Equatable, Sendable {
    var autonomiaKm: Int?
    /// De 0 a 1.
    var nivelDoTanque: Double?
    var leituraEm: Date?

    private enum Chave {
        static let conectado = "conectado"
        static let autonomia = "autonomia"
        static let tanque = "tanque"
        static let leitura = "leitura"
    }

    /// Mensagem que manda o Watch esquecer o que tinha guardado.
    static var contextoDeDesconexao: [String: Any] { [Chave.conectado: false] }

    var contexto: [String: Any] {
        var c: [String: Any] = [Chave.conectado: true]
        if let autonomiaKm { c[Chave.autonomia] = autonomiaKm }
        if let nivelDoTanque { c[Chave.tanque] = nivelDoTanque }
        if let leituraEm { c[Chave.leitura] = leituraEm.timeIntervalSince1970 }
        return c
    }

    init(autonomiaKm: Int? = nil, nivelDoTanque: Double? = nil, leituraEm: Date? = nil) {
        self.autonomiaKm = autonomiaKm
        self.nivelDoTanque = nivelDoTanque
        self.leituraEm = leituraEm
    }

    /// Nulo quando não há nada recebido ou quando o iPhone foi desligado do carro.
    init?(contexto c: [String: Any]) {
        guard c[Chave.conectado] as? Bool == true else { return nil }
        autonomiaKm = c[Chave.autonomia] as? Int
        nivelDoTanque = c[Chave.tanque] as? Double
        leituraEm = (c[Chave.leitura] as? Double).map(Date.init(timeIntervalSince1970:))
    }
}
