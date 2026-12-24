import Foundation
import Security

/// O endereço pode ter uma chave no meio: a tela mostra só o site, e o resto fica no Keychain.
struct SegredoDoServico: Codable, Equatable, Sendable {
    let endereco: URL
    let chave: String?

    var site: String { endereco.host() ?? "" }

    private static let locais = ["local", "localhost", "localdomain", "internal", "intranet", "lan", "home", "corp", "private", "arpa"]

    init(endereco texto: String, chave: String) throws {
        let texto = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        guard texto.count <= 2000, var c = URLComponents(string: texto), c.scheme?.lowercased() == "https" else {
            throw FalhaDaFerramenta("O endereço precisa começar com https://.")
        }
        guard c.user == nil, c.password == nil else { throw FalhaDaFerramenta("Tire o usuário e a senha do endereço.") }
        c.fragment = nil
        var host = (c.host ?? "").lowercased()
        if host.hasSuffix(".") { host.removeLast() }
        let partes = host.split(separator: ".", omittingEmptySubsequences: false)
        // Um IP termina em número, e um nome só da rede local não tem ponto.
        guard partes.count > 1, !partes.contains(""), let fim = partes.last, fim.range(of: "^[a-z][a-z0-9-]*[a-z0-9]$", options: .regularExpression) != nil,
              !Self.locais.contains(String(fim)), let url = c.url
        else { throw FalhaDaFerramenta("Use o endereço público do serviço, e não um IP ou um nome da rede local.") }
        var limpa = chave.trimmingCharacters(in: .whitespacesAndNewlines)
        if limpa.lowercased().hasPrefix("bearer ") { limpa = limpa.dropFirst(7).trimmingCharacters(in: .whitespaces) }
        guard limpa.count <= 4000, limpa.unicodeScalars.allSatisfy({ $0.value > 32 && $0.value < 127 }) else { throw FalhaDaFerramenta("Confira a chave: ela não pode ter espaços nem acentos.") }
        endereco = url
        self.chave = limpa.isEmpty ? nil : limpa
    }
}

/// Endereço e chave não aparecem em log nem em mensagem de erro.
extension SegredoDoServico: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    var description: String { "SegredoDoServico(oculto)" }
    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: [:]) }
}

protocol CofreDosServicos: Sendable {
    func ler(_ id: String) -> SegredoDoServico?
    func salvar(_ segredo: SegredoDoServico, em id: String) throws
    func apagar(_ id: String)
    func ids() -> [String]
}

/// Keychain só deste aparelho, sem iCloud.
struct CofreDosServicosNoKeychain: CofreDosServicos {
    private var todos: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "com.furigonetotecnologia.bino.servicos", kSecAttrSynchronizable: false]
    }

    private func busca(_ id: String) -> [CFString: Any] { todos.merging([kSecAttrAccount: id]) { $1 } }

    func ler(_ id: String) -> SegredoDoServico? {
        var item: CFTypeRef?
        guard SecItemCopyMatching(busca(id).merging([kSecReturnData: true]) { $1 } as CFDictionary, &item) == errSecSuccess, let d = item as? Data else { return nil }
        return try? JSONDecoder().decode(SegredoDoServico.self, from: d)
    }

    func salvar(_ segredo: SegredoDoServico, em id: String) throws {
        apagar(id)
        let valores: [CFString: Any] = [kSecValueData: try JSONEncoder().encode(segredo), kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        guard SecItemAdd(busca(id).merging(valores) { $1 } as CFDictionary, nil) == errSecSuccess else { throw FalhaDaFerramenta("Não consegui guardar a chave no iPhone.") }
    }

    func apagar(_ id: String) { SecItemDelete(busca(id) as CFDictionary) }

    func ids() -> [String] {
        var itens: CFTypeRef?
        guard SecItemCopyMatching(todos.merging([kSecReturnAttributes: true, kSecMatchLimit: kSecMatchLimitAll]) { $1 } as CFDictionary, &itens) == errSecSuccess else { return [] }
        return (itens as? [[CFString: Any]] ?? []).compactMap { $0[kSecAttrAccount] as? String }
    }
}
