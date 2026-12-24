import Foundation

/// O que o Watch pede ao iPhone. Quem fala com o servidor é sempre o iPhone.
enum PedidoDoWatch: Equatable, Sendable {
    case perguntar(String)
    /// Só pelo toque da pessoa, com o id de uma opção que o iPhone mandou.
    case enviar(id: String)

    var mensagem: [String: Any] {
        switch self {
        case .perguntar(let texto): ["perguntar": texto]
        case .enviar(let id): ["enviar": id]
        }
    }

    init?(mensagem m: [String: Any]) {
        if let texto = m["perguntar"] as? String { self = .perguntar(texto) }
        else if let id = m["enviar"] as? String { self = .enviar(id: id) }
        else { return nil }
    }
}

/// Resposta para o Watch. Não acrescente endereço, token nem coordenadas: do lugar vai só o nome e o bairro.
struct RespostaAoWatch: Equatable, Sendable {
    struct Opcao: Equatable, Hashable, Identifiable, Sendable {
        let id: String
        let nome: String
        var info: String?
    }

    var texto: String
    var falhou = false
    var podeErrar = false
    /// O que dá para enviar à central, um de cada vez.
    var opcoes: [Opcao] = []

    static func falha(_ texto: String) -> Self { .init(texto: texto, falhou: true) }

    init(texto: String, falhou: Bool = false, podeErrar: Bool = false, opcoes: [Opcao] = []) {
        self.texto = String(texto.prefix(1000))
        self.falhou = falhou
        self.podeErrar = podeErrar
        self.opcoes = opcoes
    }

    var mensagem: [String: Any] {
        [
            "texto": texto, "falhou": falhou, "podeErrar": podeErrar,
            "opcoes": opcoes.map { o in ["id": o.id, "nome": o.nome].merging(o.info.map { ["info": $0] } ?? [:]) { a, _ in a } },
        ]
    }

    init?(mensagem m: [String: Any]) {
        guard let texto = m["texto"] as? String else { return nil }
        self.init(
            texto: texto, falhou: m["falhou"] as? Bool ?? false, podeErrar: m["podeErrar"] as? Bool ?? false,
            opcoes: (m["opcoes"] as? [[String: String]] ?? []).compactMap { o in
                guard let id = o["id"], let nome = o["nome"] else { return nil }
                return Opcao(id: id, nome: nome, info: o["info"])
            }
        )
    }
}
