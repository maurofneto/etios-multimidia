import Foundation

/// Rota `v3/abastecimentos` (docs/contrato-iphone.md). Campo nulo é desconhecido, nunca zero.
struct Abastecimentos: Decodable, Equatable, Sendable {
    struct Item: Decodable, Equatable, Sendable, Identifiable {
        var id: String
        var t: Double
        var fonte: String?
        var litros: Double?
        var preco_litro: Double?
        var total: Double?
        var combustivel: String?
        var cheio: Bool?
        var posto: String?

        var quando: Date { Date(timeIntervalSince1970: t) }
        /// Visto pelo salto no nível do tanque: os litros são estimativa e falta o preço.
        var faltaInformar: Bool { fonte == "detectado" && preco_litro == nil }
    }

    struct Mes: Decodable, Equatable, Sendable, Identifiable {
        /// "2026-12"
        var mes: String
        var gasto: Double?
        var litros: Double?
        var custo_km: Double?
        var kml: Double?
        var incompleto: Bool?

        var id: String { mes }
    }

    var pode_registrar: Bool?
    var itens: [Item]
    var meses: [Mes]

    func mes(de data: Date, calendario: Calendar = .current) -> Mes? {
        let c = calendario.dateComponents([.year, .month], from: data)
        return meses.first { $0.mes == String(format: "%04d-%02d", c.year ?? 0, c.month ?? 0) }
    }
}

/// O que vai no POST. O mesmo `pedido` se repete nas novas tentativas, e o servidor guarda uma vez só.
struct PedidoDeAbastecimento: Codable, Equatable, Sendable, Identifiable {
    var pedido = UUID().uuidString
    var completa: String?
    var t: Int
    var litros: Double
    var preco_litro: Double
    var combustivel: String
    var cheio: Bool
    var posto: String?

    var id: String { pedido }
}

/// Guardado neste iPhone até o servidor confirmar.
struct AbastecimentoGuardado: Codable, Equatable, Sendable, Identifiable {
    var pedido: PedidoDeAbastecimento
    /// O servidor respondeu que não aceita: só sai daqui se a pessoa corrigir, tentar de novo ou apagar.
    var recusa: RecusaDoRegistro?

    var id: String { pedido.id }
}

enum RecusaDoRegistro: Codable, Equatable, Sendable {
    case dados(String?), semPermissao
}

/// O que a pessoa digitou, em texto, até virar um pedido válido.
struct RascunhoDeAbastecimento: Equatable, Sendable {
    enum Problema: Error, Equatable { case litros, preco, combustivel }

    static let limiteDeLitros = 0.0...150.0, limiteDePreco = 0.5...20.0, tamanhoDoPosto = 60

    var litros = ""
    var preco = ""
    var combustivel: EstadoDoCarro.Combustivel?
    var cheio = false
    var posto = ""
    /// Item detectado que recebe estes dados, em vez de criar outro.
    var completa: String?
    var quando: Date?

    /// "30,5" e "30.5" valem o mesmo. Com dois separadores, não dá para saber o que é.
    static func numero(_ texto: String) -> Decimal? {
        let limpo = texto.filter { !$0.isWhitespace }.replacingOccurrences(of: ",", with: ".")
        let partes = limpo.split(separator: ".", omittingEmptySubsequences: false)
        guard partes.count <= 2, let inteiro = partes.first, !inteiro.isEmpty, inteiro.count <= 6,
              partes.allSatisfy({ $0.allSatisfy { $0.isASCII && $0.isNumber } })
        else { return nil }
        return Decimal(string: limpo.hasSuffix(".") ? String(limpo.dropLast()) : limpo, locale: Locale(identifier: "en_US_POSIX"))
    }

    /// Conta em decimal: em `Double`, 30,5 x 4,19 perderia um centavo.
    static func total(litros: Decimal, preco: Decimal) -> Decimal {
        var bruto = litros * preco, limpo = Decimal()
        NSDecimalRound(&limpo, &bruto, 2, .plain)
        return limpo
    }

    var total: Decimal? {
        guard let l = Self.numero(litros), let p = Self.numero(preco), l > 0, p > 0 else { return nil }
        return Self.total(litros: l, preco: p)
    }

    func pedido(agora: Date = .now) throws(Problema) -> PedidoDeAbastecimento {
        guard let l = Self.numero(litros).map(Self.double), l > 0, Self.limiteDeLitros.contains(l) else { throw .litros }
        guard let p = Self.numero(preco).map(Self.double), Self.limiteDePreco.contains(p) else { throw .preco }
        guard let combustivel else { throw .combustivel }
        let nome = String(posto.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.tamanhoDoPosto))
        return PedidoDeAbastecimento(
            completa: completa, t: Int((quando ?? agora).timeIntervalSince1970), litros: l, preco_litro: p,
            combustivel: combustivel.chave, cheio: cheio, posto: nome.isEmpty ? nil : nome
        )
    }

    /// Pelo texto: `NSDecimalNumber.doubleValue` transforma 4,19 em 4,1899999999999995.
    private static func double(_ d: Decimal) -> Double { Double("\(d)") ?? 0 }
}

extension RascunhoDeAbastecimento {
    /// Já vem com os litros estimados; o preço é com a pessoa.
    init(completando item: Abastecimentos.Item, combustivel padrao: EstadoDoCarro.Combustivel?) {
        self.init(
            litros: item.litros.map { Textos.numero($0, casas: 1) } ?? "",
            combustivel: item.combustivel.flatMap(EstadoDoCarro.Combustivel.init(chave:)) ?? padrao,
            cheio: item.cheio ?? false, posto: item.posto ?? "", completa: item.id, quando: item.quando
        )
    }

    init(corrigindo p: PedidoDeAbastecimento) {
        self.init(
            litros: Self.texto(p.litros), preco: Self.texto(p.preco_litro), combustivel: .init(chave: p.combustivel),
            cheio: p.cheio, posto: p.posto ?? "", completa: p.completa, quando: Date(timeIntervalSince1970: TimeInterval(p.t))
        )
    }

    /// Sem separador de milhar e sem arredondar.
    private static func texto(_ v: Double) -> String { "\(v)".replacingOccurrences(of: ".", with: ",") }
}

extension PedidoDeAbastecimento {
    var total: Decimal {
        RascunhoDeAbastecimento.total(litros: Decimal(string: "\(litros)") ?? 0, preco: Decimal(string: "\(preco_litro)") ?? 0)
    }
}

extension EstadoDoCarro.Combustivel {
    /// Como o servidor escreve.
    var chave: String { rawValue.lowercased() }
    init?(chave: String) { self.init(rawValue: chave.capitalized) }
}
