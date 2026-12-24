import Foundation
import Security

/// Para acrescentar um provedor com IMAP e TLS, inclua em `todos`.
struct ProvedorDeEmail: Identifiable, Equatable, Sendable {
    let id: String
    let nome: String
    let servidor: String
    var porta: UInt16 = 993
    /// Onde a pessoa cria a senha de app, no site do provedor.
    let criarSenha: URL
    let ajuda: URL
    let passos: String
    /// O iCloud pede só o nome, sem o que vem depois do @.
    var soONome = false

    static let gmail = ProvedorDeEmail(
        id: "gmail", nome: "Gmail", servidor: "imap.gmail.com",
        criarSenha: URL(string: "https://myaccount.google.com/apppasswords")!, ajuda: URL(string: "https://support.google.com/accounts/answer/185833")!,
        passos: "Na sua Conta do Google, ligue a verificação em duas etapas e crie uma senha de app chamada Bino. Contas de trabalho ou escola podem não permitir."
    )
    static let icloud = ProvedorDeEmail(
        id: "icloud", nome: "iCloud", servidor: "imap.mail.me.com",
        criarSenha: URL(string: "https://account.apple.com")!, ajuda: URL(string: "https://support.apple.com/pt-br/102654")!,
        passos: "Na sua Conta Apple, abra Início de sessão e segurança, depois Senhas específicas de apps, e crie uma chamada Bino.",
        soONome: true
    )
    static let todos = [gmail, icloud]

    /// Os nomes de usuário para tentar, em ordem.
    func usuarios(_ email: String) -> [String] { soONome ? [String(email.prefix { $0 != "@" }), email] : [email] }
}

struct ContaDeEmail: Codable, Equatable, Sendable {
    var provedor: String
    var email: String
    var usuario: String
    var senha: String
}

/// A senha não aparece em log nem em mensagem de erro.
extension ContaDeEmail: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    var description: String { "ContaDeEmail(oculta)" }
    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: [:]) }
}

protocol CofreDoEmail: Sendable {
    func ler() -> ContaDeEmail?
    func salvar(_ conta: ContaDeEmail) throws
    func apagar()
}

/// Keychain só deste aparelho, sem iCloud.
struct CofreDoEmailNoKeychain: CofreDoEmail {
    private var busca: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "com.furigonetotecnologia.bino.email", kSecAttrAccount: "conta", kSecAttrSynchronizable: false]
    }

    func ler() -> ContaDeEmail? {
        var item: CFTypeRef?
        guard SecItemCopyMatching(busca.merging([kSecReturnData: true]) { $1 } as CFDictionary, &item) == errSecSuccess, let d = item as? Data else { return nil }
        return try? JSONDecoder().decode(ContaDeEmail.self, from: d)
    }

    func salvar(_ conta: ContaDeEmail) throws {
        apagar()
        let valores: [CFString: Any] = [kSecValueData: try JSONEncoder().encode(conta), kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        guard SecItemAdd(busca.merging(valores) { $1 } as CFDictionary, nil) == errSecSuccess else { throw FalhaDaFerramenta("Não consegui guardar a senha no iPhone.") }
    }

    func apagar() { SecItemDelete(busca as CFDictionary) }
}
