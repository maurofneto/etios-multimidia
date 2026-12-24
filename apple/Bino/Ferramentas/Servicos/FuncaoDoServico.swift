import CryptoKit
import Foundation

/// Uma função oferecida por um serviço de fora. Nome, descrição e parâmetros são texto de terceiros, já limpos e encurtados.
struct FuncaoDoServico: Codable, Equatable, Identifiable, Sendable {
    /// Como o serviço chama.
    let nome: String
    let titulo: String
    let descricao: String
    /// JSON Schema só com o que o Bino usa.
    let parametros: String
    /// É o que o serviço declara, sem garantia.
    let soLeitura: Bool
    /// Resumo de tudo o que o serviço mandou sobre a função, inclusive o que foi cortado.
    let marca: String

    var id: String { nome }

    static let maximoDoEsquema = 4000

    /// Nulo quando o Bino não consegue usar a função.
    init?(_ v: ValorJSON) {
        guard let nome = v["name"]?.comoTexto, (1...128).contains(nome.count), nome == TextoDeFora.linha(nome, 128) else { return nil }
        let bruto = v["inputSchema"] ?? .objeto([:])
        // Estes parâmetros teriam de ir também no cabeçalho do pedido.
        guard !bruto.temChave("x-mcp-header"), let esquema = EsquemaDeFora.limpar(bruto), esquema.dados.count <= Self.maximoDoEsquema else { return nil }
        self.nome = nome
        let anotacoes = v["annotations"]
        let titulo = TextoDeFora.linha(v["title"]?.comoTexto ?? anotacoes?["title"]?.comoTexto ?? nome, 60)
        self.titulo = titulo.isEmpty ? nome : titulo
        descricao = TextoDeFora.linha(v["description"]?.comoTexto ?? "", 500)
        parametros = String(decoding: esquema.dados, as: UTF8.self)
        soLeitura = anotacoes?["readOnlyHint"] == .logico(true)
        let tudo = ValorJSON.lista([.texto(nome), v["title"] ?? .nulo, v["description"] ?? .nulo, bruto, anotacoes ?? .nulo])
        marca = SHA256.hash(data: tudo.dados).map { String(format: "%02x", $0) }.joined()
    }

    var campos: [String] {
        guard case .objeto(let p)? = (try? ValorJSON(json: Data(parametros.utf8)))?["properties"] else { return [] }
        return p.keys.sorted()
    }

    /// Começa com o id da ferramenta: nunca toma o lugar de uma função do Bino. O servidor aceita até 41 letras minúsculas, números e "_".
    func nomeNaIA(_ servico: String) -> String {
        let simples = String(nome.lowercased().unicodeScalars.map { $0.isASCII && $0.properties.isAlphabetic || ("0"..."9").contains($0) ? Character($0) : "_" })
        let resumo = SHA256.hash(data: Data(nome.utf8)).prefix(3).map { String(format: "%02x", $0) }.joined()
        return "\(servico)_\(simples.prefix(24))_\(resumo)"
    }
}

enum TextoDeFora {
    /// Uma linha, sem caracteres invisíveis.
    static func linha(_ t: String, _ maximo: Int) -> String {
        String(TextoDoEmail.limpar(String(t.prefix(maximo * 4))).replacingOccurrences(of: "\n", with: " ").prefix(maximo))
    }

    /// Mantém o texto como está, mas sem o que a pessoa não veria no cartão.
    static func visivel(_ v: ValorJSON) -> ValorJSON {
        switch v {
        case .texto(let t): .texto(visivel(t))
        case .lista(let l): .lista(l.map(visivel))
        case .objeto(let o): .objeto(Dictionary(o.map { (visivel($0.key), visivel($0.value)) }) { a, _ in a })
        default: v
        }
    }

    private static func visivel(_ t: String) -> String {
        String(String.UnicodeScalarView(t.unicodeScalars.filter {
            $0 == "\n" || $0 == "\t" || ![.control, .format, .privateUse, .surrogate, .unassigned].contains($0.properties.generalCategory)
        }))
    }
}

/// Deixa no esquema só o que a API da IA aceita, para um serviço malfeito não derrubar a conversa inteira.
enum EsquemaDeFora {
    static func limpar(_ v: ValorJSON) -> ValorJSON? {
        guard case .objeto(let o) = v, o["type"] == nil || o["type"] == .texto("object"), case .objeto(var r)? = parte(v, 0) else { return nil }
        r["type"] = .texto("object")
        r["anyOf"] = nil
        if r["properties"] == nil { r["properties"] = .objeto([:]) }
        return .objeto(r)
    }

    /// Nulo quando um nome de campo não serve para a IA.
    private static func parte(_ v: ValorJSON, _ nivel: Int) -> ValorJSON? {
        guard case .objeto(let o) = v, nivel < 8 else { return .objeto([:]) }
        var r: [String: ValorJSON] = [:]
        switch o["type"] {
        case .texto(let t)? where tipos.contains(t): r["type"] = .texto(t)
        case .lista(let l)? where !l.isEmpty && l.allSatisfy({ tipos.contains($0.comoTexto ?? "") }): r["type"] = .lista(l)
        default: break
        }
        if let d = o["description"]?.comoTexto { r["description"] = .texto(TextoDeFora.linha(d, 200)) }
        if case .lista(let l)? = o["enum"], !l.isEmpty, l.count <= 100 { r["enum"] = TextoDeFora.visivel(.lista(l)) }
        for k in ["minimum", "maximum", "minItems", "maxItems"] {
            switch o[k] {
            case .inteiro?, .decimal?: r[k] = o[k]
            default: break
            }
        }
        if let i = o["items"] {
            guard let limpo = parte(i, nivel + 1) else { return nil }
            r["items"] = limpo
        }
        if case .lista(let l)? = o["anyOf"] ?? o["oneOf"], !l.isEmpty {
            let limpos = l.compactMap { parte($0, nivel + 1) }
            guard limpos.count == l.count else { return nil }
            r["anyOf"] = .lista(limpos)
        }
        if case .objeto(let p)? = o["properties"] {
            var novos: [String: ValorJSON] = [:]
            for (k, v) in p {
                guard k.range(of: "^[A-Za-z0-9_.-]{1,64}$", options: .regularExpression) != nil, let limpo = parte(v, nivel + 1) else { return nil }
                novos[k] = limpo
            }
            r["properties"] = .objeto(novos)
            if case .lista(let l)? = o["required"] { r["required"] = .lista(l.filter { novos[$0.comoTexto ?? ""] != nil }) }
        }
        return .objeto(r)
    }

    private static let tipos: Set = ["object", "array", "string", "number", "integer", "boolean", "null"]
}

extension ValorJSON {
    func temChave(_ chave: String) -> Bool {
        switch self {
        case .lista(let l): l.contains { $0.temChave(chave) }
        case .objeto(let o): o.contains { $0.key == chave || $0.value.temChave(chave) }
        default: false
        }
    }
}
