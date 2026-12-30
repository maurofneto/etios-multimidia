import Foundation

/// Casa e Trabalho aparecem só pelo nome: o servidor não diz onde ficam.
enum Favorito: String, Codable, Hashable, Sendable {
    case casa, trab

    var nome: String { self == .casa ? "Casa" : "Trabalho" }
}

struct Lugar: Decodable, Hashable, Sendable {
    static let limiteDaBusca = 80, maximoDeResultados = 8

    let nome: String
    let lat: Double
    let lon: Double
    /// Bairro, ou como o ponto foi estimado.
    var info: String?

    struct Invalido: Error {}
    private enum Chave: String, CodingKey { case nome, lat, lon, info }

    init(nome: String, lat: Double, lon: Double, info: String? = nil) throws {
        let limpo = nome.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !limpo.isEmpty, (-90...90).contains(lat), (-180...180).contains(lon) else { throw Invalido() }
        self.nome = String(limpo.prefix(80))
        self.lat = lat
        self.lon = lon
        self.info = info.flatMap { $0.isEmpty ? nil : String($0.prefix(120)) }
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Chave.self)
        try self.init(
            nome: c.decode(String.self, forKey: .nome), lat: c.decode(Double.self, forKey: .lat), lon: c.decode(Double.self, forKey: .lon),
            info: try? c.decode(String.self, forKey: .info)
        )
    }
}

/// Um lugar com defeito não derruba a lista.
struct ListaDeLugares: Decodable, Equatable, Sendable {
    let lugares: [Lugar]

    private struct Talvez: Decodable {
        let lugar: Lugar?
        init(from decoder: any Decoder) { lugar = try? Lugar(from: decoder) }
    }

    init(from decoder: any Decoder) throws {
        var vistos = Set<Lugar>()
        lugares = try [Talvez](from: decoder).compactMap(\.lugar).filter { vistos.insert($0).inserted }
            .prefix(Lugar.maximoDeResultados).map { $0 }
    }
}

struct ResultadoDaBusca: Decodable, Equatable, Sendable { let itens: ListaDeLugares }

struct Destinos: Decodable, Equatable, Sendable {
    var pode_enviar: Bool?
    var casa: Bool?
    var trab: Bool?
    var recentes: ListaDeLugares?
    var envio: EnvioDeDestino?

    var favoritos: [Favorito] { (casa == true ? [.casa] : []) + (trab == true ? [.trab] : []) }
}

struct EnvioDeDestino: Decodable, Equatable, Sendable {
    enum Estado: String, Sendable { case aguardando, mostrado, aceito, recusado, vencido }

    var id: String
    var nome: String?
    var t: Double?
    var estado: String?

    var situacao: Estado? { estado.flatMap(Estado.init) }
    /// Ainda pode mudar na central.
    var emAberto: Bool { situacao == .aguardando || situacao == .mostrado }
}

/// O `POST` responde com o `envio`, dentro da chave ou direto.
struct DestinoRecebido: Decodable, Equatable, Sendable {
    let envio: EnvioDeDestino

    private enum Chave: String, CodingKey { case envio }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Chave.self)
        envio = try c.contains(.envio) ? c.decode(EnvioDeDestino.self, forKey: .envio) : EnvioDeDestino(from: decoder)
    }
}

enum AlvoDoDestino: Hashable, Sendable {
    case lugar(Lugar), favorito(Favorito)

    var nome: String {
        switch self {
        case .lugar(let l): l.nome
        case .favorito(let f): f.nome
        }
    }
}

/// O que fazer com a rota que já está no carro. Quem está na central ainda confirma.
enum ModoDaRota: String, Codable, CaseIterable, Hashable, Sendable {
    case parada, trocar

    var nome: String { self == .parada ? "Adicionar parada" : "Trocar destino" }
}

/// O mesmo `pedido` se repete nas novas tentativas, e a central mostra um cartão só.
struct PedidoDeDestino: Encodable, Equatable, Sendable {
    var pedido = UUID().uuidString
    var nome: String?
    var lat: Double?
    var lon: Double?
    var fav: Favorito?
    /// Nulo fica fora do JSON: servidor antigo não precisa conhecer.
    var modo: ModoDaRota?

    init(_ alvo: AlvoDoDestino, modo: ModoDaRota? = nil) {
        self.modo = modo
        switch alvo {
        case .lugar(let l): (nome, lat, lon) = (l.nome, l.lat, l.lon)
        case .favorito(let f): fav = f
        }
    }
}
