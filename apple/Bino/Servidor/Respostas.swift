import Foundation

/// Formatos do servidor (central/painel/app.py). Coordenadas de trajetos e destinos não são lidas.
enum Resposta {
    /// Os sensores chegam como texto; aceita número também e ignora o que não for número.
    struct Numero: Decodable, Sendable {
        let valor: Double?
        init(from decoder: any Decoder) throws {
            let c = try decoder.singleValueContainer()
            let lido = (try? c.decode(Double.self)) ?? (try? c.decode(String.self)).flatMap(Double.init)
            valor = lido.flatMap { $0.isFinite ? $0 : nil }
        }
    }

    struct Ultima: Decodable, Sendable {
        let total: Int
        let recebido: Double?
        let agora: Double?
        let sessao: String?
        let dados: [String: Numero]?
    }

    /// Vazio quando não há posição conhecida.
    struct Estacionado: Decodable, Sendable {
        let andando: Bool?
        let lat: Double?
        let lon: Double?
    }

    struct Tanque: Decodable, Sendable {
        let pct: Double?
        let fonte: String?
    }

    struct Consumo: Decodable, Sendable {
        let base: Double?
        let ref: Double?
        let longo: Double?
        let autonomia: Double?
        let faixa: [Double]?
        let capacidade: Double?
        let reserva: Double?
    }

    struct Ajustes: Decodable, Sendable {
        let combustivel: String?
    }

    struct Viagens: Decodable, Sendable {
        struct Viagem: Decodable, Sendable {
            let ini: Double
            let km: Double?
            let fim: Double?
            let kml: Double?
            let custo: Double?
            let destino: String?
            let max: Double?
        }
        let viagens: [Viagem]
    }

    struct Manutencoes: Decodable, Sendable {
        struct Item: Decodable, Sendable {
            let nome: String
            let status: String?
            let falta_km: Double?
            let falta_dias: Double?
            let cada_km: Double?
            let cada_meses: Double?
        }
        let itens: [Item]
    }
}

extension EstadoDoCarro {
    mutating func aplicar(_ r: Resposta.Ultima, recebidaEm agoraLocal: Date) {
        leituraEm = nil
        velocidade = nil
        (bateriaV, motorC) = (nil, nil)
        emSimulacao = r.sessao == "simulacao"
        guard r.total > 0, !emSimulacao, let recebido = r.recebido, let agora = r.agora else { return }
        // A idade vem do relógio do servidor, que pode diferir do relógio do iPhone.
        leituraEm = agoraLocal.addingTimeInterval(-max(0, agora - recebido))
        velocidade = r.dados?["kd"]?.valor
        bateriaV = r.dados?["kff1238"]?.valor
        motorC = r.dados?["k5"]?.valor
    }

    mutating func aplicar(_ r: Resposta.Estacionado) {
        if r.andando == true {
            localizacao = .andando
        } else if let lat = r.lat, let lon = r.lon, abs(lat) <= 90, abs(lon) <= 180, !(lat == 0 && lon == 0) {
            localizacao = .parado(Posicao(latitude: lat, longitude: lon))
        } else {
            localizacao = nil
        }
    }

    mutating func aplicar(_ r: Resposta.Tanque) {
        nivelDoTanque = r.pct.map { min(max($0 / 100, 0), 1) }
        tanqueEstimado = r.fonte == "estimado"
    }

    mutating func aplicar(_ r: Resposta.Consumo) {
        let medido = r.ref != nil || r.longo != nil
        autonomiaKm = r.autonomia.flatMap(Self.kmInteiro)
        autonomiaSemConsumoMedido = !medido
        kmPorLitro = medido ? r.base : nil
        (capacidadeDoTanque, reservaDoTanque) = (r.capacidade, r.reserva)
        faixaKm = nil
        if let f = r.faixa, f.count == 2, let a = Self.kmInteiro(f[0]), let b = Self.kmInteiro(f[1]), a <= b {
            faixaKm = a...b
        }
    }

    mutating func aplicar(_ r: Resposta.Ajustes) {
        combustivel = switch r.combustivel {
        case "etanol": .etanol
        case "gasolina": .gasolina
        default: nil
        }
    }

    mutating func aplicar(_ r: Resposta.Viagens) {
        viagens = r.viagens.map {
            Viagem(inicio: Date(timeIntervalSince1970: $0.ini), km: $0.km ?? 0, fim: $0.fim.map(Date.init(timeIntervalSince1970:)),
                   kmPorLitro: $0.kml, custo: $0.custo, destino: $0.destino, velocidadeMaxima: $0.max)
        }
    }

    mutating func aplicar(_ r: Resposta.Manutencoes) {
        manutencao = Manutencao(itens: r.itens.map {
            let status: Manutencao.Status = switch $0.status {
            case "ok": .ok
            case "logo": .logo
            case "vencido": .vencido
            default: .semDado
            }
            return .init(nome: $0.nome, status: status, faltaKm: $0.falta_km, faltaDias: $0.falta_dias, cadaKm: $0.cada_km, cadaMeses: $0.cada_meses)
        })
    }

    private static func kmInteiro(_ v: Double) -> Int? {
        (0...100_000).contains(v) ? Int(v.rounded()) : nil
    }
}
