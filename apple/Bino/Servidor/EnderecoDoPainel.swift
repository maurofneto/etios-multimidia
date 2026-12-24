import Foundation

/// Endereço do painel, com o token. É um segredo: a descrição nunca mostra o conteúdo.
struct EnderecoDoPainel: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    enum Invalido: Error, Equatable {
        case vazio, semHTTPS, formato
    }

    /// https://host/TOKEN, sem barra no fim.
    let segredo: String

    init(texto: String) throws(Invalido) {
        let limpo = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !limpo.isEmpty else { throw .vazio }
        guard let partes = URLComponents(string: limpo), let esquema = partes.scheme?.lowercased() else { throw .formato }
        guard let host = partes.host?.lowercased(), !host.isEmpty, partes.user == nil, partes.password == nil else {
            throw esquema == "https" ? .formato : .semHTTPS
        }
        guard esquema == "https" || (esquema == "http" && Self.aceitaSemCriptografia(host)) else { throw .semHTTPS }

        // Só /TOKEN ou /TOKEN/v3. Isso também recusa /torque/TOKEN, que é a rota de gravação.
        var pedacos = partes.percentEncodedPath.split(separator: "/").map(String.init)
        if pedacos.count == 2, pedacos[1] == "v3" { pedacos.removeLast() }
        guard pedacos.count == 1, let token = pedacos.first, token != ".", token != ".." else { throw .formato }

        var base = URLComponents()
        base.scheme = esquema
        base.host = host
        base.port = partes.port
        base.percentEncodedPath = "/" + token
        guard let url = base.url else { throw .formato }
        segredo = url.absoluteString
    }

    func url(de rota: RotaDoPainel) -> URL? {
        URL(string: segredo + "/" + rota.rawValue)
    }

    /// Só host e porta, sem o token.
    var servidor: String {
        let u = URLComponents(string: segredo)
        return (u?.host ?? "") + (u?.port.map { ":\($0)" } ?? "")
    }

    static func aceitaSemCriptografia(_ host: String) -> Bool {
        #if DEBUG
        ["localhost", "127.0.0.1"].contains(host)
        #else
        false
        #endif
    }

    var description: String { "EnderecoDoPainel(oculto)" }
    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: [:]) }
}

/// As únicas rotas do app. O `ClienteDoPainel` só lê; a de abastecimentos também recebe o POST do `RegistroDeAbastecimento`.
enum RotaDoPainel: String, CaseIterable, Sendable {
    case ultima
    case tanque = "v3/tanque"
    case consumo = "v3/consumo"
    case ajustes = "v3/ajustes"
    case viagens = "v3/viagens"
    case manutencao = "v3/manutencao"
    case abastecimentos = "v3/abastecimentos"
}
