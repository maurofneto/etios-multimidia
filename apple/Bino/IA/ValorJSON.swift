import Foundation

/// JSON qualquer. O que a IA devolve volta para ela com os mesmos valores, inclusive os blocos que o app não conhece.
enum ValorJSON: Codable, Equatable, Sendable {
    case nulo, logico(Bool), inteiro(Int), decimal(Double), texto(String), lista([ValorJSON]), objeto([String: ValorJSON])

    init(from decoder: any Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .nulo }
        else if let v = try? c.decode(Bool.self) { self = .logico(v) }
        else if let v = try? c.decode(Int.self) { self = .inteiro(v) }
        else if let v = try? c.decode(Double.self) { self = .decimal(v) }
        else if let v = try? c.decode(String.self) { self = .texto(v) }
        else if let v = try? c.decode([ValorJSON].self) { self = .lista(v) }
        else { self = .objeto(try c.decode([String: ValorJSON].self)) }
    }

    func encode(to encoder: any Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .nulo: try c.encodeNil()
        case .logico(let v): try c.encode(v)
        case .inteiro(let v): try c.encode(v)
        case .decimal(let v): try c.encode(v)
        case .texto(let v): try c.encode(v)
        case .lista(let v): try c.encode(v)
        case .objeto(let v): try c.encode(v)
        }
    }

    init(json: Data) throws { self = try JSONDecoder().decode(ValorJSON.self, from: json) }

    var dados: Data {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? e.encode(self)) ?? Data("null".utf8)
    }

    subscript(_ chave: String) -> ValorJSON? { if case .objeto(let o) = self { o[chave] } else { nil } }
    var comoTexto: String? { if case .texto(let t) = self { t } else { nil } }

    /// Todos os textos guardados sob a chave, em qualquer profundidade.
    func textos(de chave: String) -> [String] {
        switch self {
        case .lista(let l): l.flatMap { $0.textos(de: chave) }
        case .objeto(let o): o.sorted { $0.key < $1.key }.flatMap { k, v in k == chave ? v.comoTexto.map { [$0] } ?? [] : v.textos(de: chave) }
        default: []
        }
    }
}
