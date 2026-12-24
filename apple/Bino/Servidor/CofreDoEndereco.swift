import Foundation
import Security

protocol CofreDoEndereco: Sendable {
    /// Nulo quando não há endereço salvo; erro quando o cofre não abriu.
    func ler() throws -> EnderecoDoPainel?
    func salvar(_ endereco: EnderecoDoPainel) throws
    func apagar() throws
}

/// Keychain só deste aparelho, sem iCloud.
struct CofreNoKeychain: CofreDoEndereco {
    var servico = "com.furigonetotecnologia.bino.painel"
    var conta = "endereco"

    /// Endereço recebido por código e ainda não testado, à parte do que está em uso.
    static let pendente = CofreNoKeychain(conta: "pendente")

    private var busca: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: servico, kSecAttrAccount: conta,
         kSecAttrSynchronizable: false]
    }

    func ler() throws -> EnderecoDoPainel? {
        var pedido = busca
        pedido[kSecReturnData] = true
        var item: CFTypeRef?
        switch SecItemCopyMatching(pedido as CFDictionary, &item) {
        case errSecItemNotFound: return nil
        case errSecSuccess:
            guard let dados = item as? Data, let endereco = try? EnderecoDoPainel(texto: String(decoding: dados, as: UTF8.self))
            else { throw ErroDoPainel.cofre }
            return endereco
        default: throw ErroDoPainel.cofre
        }
    }

    func salvar(_ endereco: EnderecoDoPainel) throws {
        let valores: [CFString: Any] = [
            kSecValueData: Data(endereco.segredo.utf8),
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        var status = SecItemUpdate(busca as CFDictionary, valores as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(busca.merging(valores) { $1 } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw ErroDoPainel.cofre }
    }

    func apagar() throws {
        let status = SecItemDelete(busca as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw ErroDoPainel.cofre }
    }
}
