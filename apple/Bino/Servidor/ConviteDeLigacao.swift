import Foundation

/// O servidor e um código de uso único: 8 letras ou números no QR Code, 6 números quando digitado.
/// O código vale um acesso, então a descrição nunca o mostra.
struct ConviteDeLigacao: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    enum Invalido: Error, Equatable {
        case outroQR, servidor, codigo
    }

    /// Só o host, com a porta quando houver. Não é segredo.
    let servidor: String
    private let base: String
    private let codigo: String

    /// Aceita apenas https://HOST/parear/CODIGO.
    init(qr: String) throws(Invalido) {
        guard let partes = URLComponents(string: qr), let esquema = partes.scheme?.lowercased(),
              let host = partes.host?.lowercased(), Self.hostValido(host),
              esquema == "https" || (esquema == "http" && EnderecoDoPainel.aceitaSemCriptografia(host)),
              partes.user == nil, partes.password == nil, partes.query == nil, partes.fragment == nil
        else { throw .outroQR }
        let caminho = partes.percentEncodedPath.split(separator: "/", omittingEmptySubsequences: false)
        guard caminho.count == 3, caminho[0].isEmpty, caminho[1] == "parear", Self.codigoDoQRValido(caminho[2].uppercased())
        else { throw .outroQR }
        self.init(esquema: esquema, host: host, porta: partes.port, codigo: caminho[2].uppercased())
    }

    init(servidor texto: String, codigo digitado: String) throws(Invalido) {
        var limpo = texto.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if limpo.hasPrefix("https://") { limpo.removeFirst("https://".count) }
        if limpo.hasSuffix("/") { limpo.removeLast() }
        // Com caminho, pode ser o endereço completo, que tem o token: não serve aqui.
        guard let partes = URLComponents(string: "https://" + limpo), let host = partes.host, Self.hostValido(host),
              partes.path.isEmpty, partes.user == nil, partes.password == nil, partes.query == nil, partes.fragment == nil
        else { throw .servidor }
        let codigo = Self.digitos(digitado)
        guard codigo.count == Self.tamanhoDigitado else { throw .codigo }
        self.init(esquema: EnderecoDoPainel.aceitaSemCriptografia(host) ? "http" : "https", host: host, porta: partes.port, codigo: codigo)
    }

    private init(esquema: String, host: String, porta: Int?, codigo: String) {
        servidor = host + (porta.map { ":\($0)" } ?? "")
        base = "\(esquema)://\(servidor)"
        self.codigo = codigo
    }

    var url: URL? { URL(string: "\(base)/parear/\(codigo)") }

    /// O endereço que o app passa a usar, com o token recebido.
    func endereco(comToken token: String) -> EnderecoDoPainel? {
        let aceitos = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")
        guard (8...512).contains(token.count), token.unicodeScalars.allSatisfy(aceitos.contains) else { return nil }
        return try? EnderecoDoPainel(texto: "\(base)/\(token)")
    }

    static let tamanhoDigitado = 6

    /// Só os números, até 6: aceita colar "123 456" ou "123-456".
    static func digitos(_ texto: String) -> String {
        String(texto.filter { $0.isASCII && $0.isNumber }.prefix(tamanhoDigitado))
    }

    private static func codigoDoQRValido(_ c: String) -> Bool {
        c.count == 8 && c.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }

    /// Só ASCII: um host com letras parecidas de outro alfabeto enganaria na confirmação.
    private static func hostValido(_ h: String) -> Bool {
        let partes = h.split(separator: ".", omittingEmptySubsequences: false)
        return (partes.count > 1 || EnderecoDoPainel.aceitaSemCriptografia(h)) && partes.allSatisfy { p in
            !p.isEmpty && !p.hasPrefix("-") && !p.hasSuffix("-")
                && p.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
        }
    }

    var description: String { "ConviteDeLigacao(oculto)" }
    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: [:]) }
}
