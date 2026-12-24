import Foundation

/// Tudo o que o iPhone manda ao Watch. Não acrescente endereço, token nem localização aqui.
struct ResumoParaWatch: Equatable, Sendable {
    var autonomiaKm: Int?
    /// De 0 a 1.
    var nivelDoTanque: Double?
    var leituraEm: Date?
    /// O nome que a pessoa deu ao carro.
    var nome: String?
    /// Id do perfil. Quando muda, o Watch esquece a conversa.
    var perfil: String?

    private enum Chave {
        static let conectado = "conectado"
        static let autonomia = "autonomia"
        static let tanque = "tanque"
        static let leitura = "leitura"
        static let nome = "nome"
        static let perfil = "perfil"
    }

    /// Mensagem que manda o Watch esquecer o que tinha guardado.
    static var contextoDeDesconexao: [String: Any] { [Chave.conectado: false] }

    var contexto: [String: Any] {
        var c: [String: Any] = [Chave.conectado: true]
        if let autonomiaKm { c[Chave.autonomia] = autonomiaKm }
        if let nivelDoTanque { c[Chave.tanque] = nivelDoTanque }
        if let leituraEm { c[Chave.leitura] = leituraEm.timeIntervalSince1970 }
        if let nome { c[Chave.nome] = nome }
        if let perfil { c[Chave.perfil] = perfil }
        return c
    }

    init(autonomiaKm: Int? = nil, nivelDoTanque: Double? = nil, leituraEm: Date? = nil, nome: String? = nil, perfil: String? = nil) {
        self.autonomiaKm = autonomiaKm
        self.nivelDoTanque = nivelDoTanque
        self.leituraEm = leituraEm
        self.nome = nome
        self.perfil = perfil
    }

    /// Nulo quando não há nada recebido ou quando o iPhone foi desligado do carro.
    init?(contexto c: [String: Any]) {
        guard c[Chave.conectado] as? Bool == true else { return nil }
        autonomiaKm = c[Chave.autonomia] as? Int
        nivelDoTanque = c[Chave.tanque] as? Double
        leituraEm = (c[Chave.leitura] as? Double).map(Date.init(timeIntervalSince1970:))
        nome = c[Chave.nome] as? String
        perfil = c[Chave.perfil] as? String
    }
}
