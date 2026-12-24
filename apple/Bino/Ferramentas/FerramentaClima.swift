import CoreLocation
import Foundation
import Observation

/// Previsão do Open-Meteo, sem conta nem chave. Vai só a cidade digitada ou a posição arredondada, nunca o acesso do carro.
@Observable
final class FerramentaClima: Ferramenta {
    let id = "clima", nome = "Clima", icone = "cloud.sun.fill"
    let descricao = "Previsão do Open-Meteo. Ele recebe a cidade que você digitar ou a sua região aproximada, com margem de uns 10 km."
    let ligacao = LigacaoDaFerramenta.conectavel
    /// Vazia: usa a localização aproximada.
    var cidade: String { didSet { preferencias.set(cidade, forKey: Self.chave) } }

    @ObservationIgnored private let preferencias: UserDefaults
    @ObservationIgnored private let sessao: URLSession
    @ObservationIgnored private let local: any LocalAproximado
    private static let chave = "cidadeDoClima"

    init(preferencias: UserDefaults = .standard, configuracao: URLSessionConfiguration? = nil, local: (any LocalAproximado)? = nil) {
        self.preferencias = preferencias
        cidade = preferencias.string(forKey: Self.chave) ?? ""
        let c = configuracao ?? .ephemeral
        c.timeoutIntervalForRequest = 12
        sessao = URLSession(configuration: c)
        self.local = local ?? LocalDoIPhone()
    }

    struct Pedido: Codable, Equatable { var cidade: String?, dia: String? }

    let funcoes = [FuncaoDaFerramenta(
        nome: "clima_ver", descricao: "Temperatura e chance de chuva de hoje ou de amanhã.",
        parametros: #"{"type":"object","properties":{"cidade":{"type":"string","description":"Sem ela, a região da pessoa"},"dia":{"type":"string","enum":["hoje","amanha"]}}}"#,
        altera: false, fazendo: "Vendo o clima"
    )]

    private var cidadeSalva: String? {
        let c = cidade.trimmingCharacters(in: .whitespacesAndNewlines)
        return c.isEmpty ? nil : String(c.prefix(80))
    }

    func conectar() async throws {
        if let c = cidadeSalva { _ = try await achar(c) } else {
            guard await local.pedirPermissao() else { throw FalhaDaFerramenta("Sem a localização, digite uma cidade e toque em Conectar.") }
        }
    }

    func executar(_ funcao: String, argumentos: Data, agora: Date) async throws -> ResultadoDaFerramenta {
        let p = try JSONDecoder().decode(Pedido.self, from: argumentos)
        let ponto: (nome: String, lat: Double, lon: Double)
        if let c = p.cidade ?? cidadeSalva { ponto = try await achar(c) } else {
            guard let aqui = await local.agora() else { throw FalhaDaFerramenta("Não consegui a sua região. Diga a cidade ou salve uma em Ajustes do Bino.") }
            ponto = ("Na sua região", Self.arredondar(aqui.lat), Self.arredondar(aqui.lon))
        }
        let r = try await ler(Previsao.self, "https://api.open-meteo.com/v1/forecast", [
            "latitude": "\(ponto.lat)", "longitude": "\(ponto.lon)", "current": "temperature_2m,weather_code", "timezone": "auto", "forecast_days": "2",
            "daily": "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max",
        ])
        let i = p.dia == "amanha" ? 1 : 0
        guard r.daily.temperature_2m_max.indices.contains(i), r.daily.temperature_2m_min.indices.contains(i),
              let max = r.daily.temperature_2m_max[i], let min = r.daily.temperature_2m_min[i]
        else { throw FalhaDaFerramenta("A previsão veio incompleta. Tente mais tarde.") }
        func graus(_ v: Double) -> String { "\(Int(v.rounded()))°" }
        var t = "\(ponto.nome)\(i == 1 ? ", amanhã" : ""): "
        if i == 0, let a = r.current { t += "\(graus(a.temperature_2m)) agora, \(Self.ceu(a.weather_code)). Hoje, " }
        else if let codigo = r.daily.weather_code[safe: i] ?? nil { t += "\(Self.ceu(codigo)), " }
        t += "de \(graus(min)) a \(graus(max))"
        if let chuva = r.daily.precipitation_probability_max[safe: i] ?? nil { t += ", com \(chuva)% de chance de chuva" }
        return .texto(t + ".", fonte: "Open-Meteo.com")
    }

    static func arredondar(_ v: Double) -> Double { (v * 10).rounded() / 10 }

    private struct Previsao: Decodable {
        struct Agora: Decodable { let temperature_2m: Double, weather_code: Int }
        struct Dias: Decodable {
            let weather_code: [Int?], temperature_2m_max: [Double?], temperature_2m_min: [Double?], precipitation_probability_max: [Int?]
        }
        let current: Agora?
        let daily: Dias
    }

    private struct Cidades: Decodable {
        struct Cidade: Decodable { let name: String, latitude: Double, longitude: Double, admin1: String? }
        let results: [Cidade]?
    }

    private func achar(_ nome: String) async throws -> (nome: String, lat: Double, lon: Double) {
        let r = try await ler(Cidades.self, "https://geocoding-api.open-meteo.com/v1/search", ["name": nome, "count": "1", "language": "pt", "format": "json"])
        guard let c = r.results?.first else { throw FalhaDaFerramenta("Não achei a cidade \"\(nome)\".") }
        return ("\(c.name)\(c.admin1.map { ", \($0)" } ?? "")", c.latitude, c.longitude)
    }

    private func ler<T: Decodable>(_ tipo: T.Type, _ base: String, _ parametros: [String: String]) async throws -> T {
        var u = URLComponents(string: base)!
        u.queryItems = parametros.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = u.url, let (dados, resposta) = try? await sessao.data(from: url), (resposta as? HTTPURLResponse)?.statusCode == 200,
              let valor = try? JSONDecoder().decode(tipo, from: dados)
        else { throw FalhaDaFerramenta("O serviço de clima não respondeu. Tente mais tarde.") }
        return valor
    }

    /// Códigos de tempo da OMM, como o Open-Meteo usa.
    static func ceu(_ codigo: Int) -> String {
        switch codigo {
        case 0, 1: "céu limpo"
        case 2: "parcialmente nublado"
        case 3: "nublado"
        case 45, 48: "com neblina"
        case 51...57: "com garoa"
        case 61...67, 80...82: "com chuva"
        case 71...77, 85, 86: "com neve"
        case 95...99: "com trovoadas"
        default: "tempo variável"
        }
    }
}

private extension Array { subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil } }

@MainActor
protocol LocalAproximado: AnyObject {
    /// A pessoa ainda não respondeu ao pedido do sistema.
    var semResposta: Bool { get }
    func pedirPermissao() async -> Bool
    func agora() async -> (lat: Double, lon: Double)?
}

extension LocalAproximado {
    var semResposta: Bool { false }
}

/// Uma leitura por vez, só enquanto a pergunta está aberta.
final class LocalDoIPhone: NSObject, LocalAproximado {
    private let gerente = CLLocationManager()
    private var permissao: [CheckedContinuation<Bool, Never>] = []
    private var leitura: [CheckedContinuation<(lat: Double, lon: Double)?, Never>] = []

    init(preciso: Bool = false) {
        super.init()
        gerente.desiredAccuracy = preciso ? kCLLocationAccuracyHundredMeters : kCLLocationAccuracyReduced
        gerente.delegate = self
    }

    private var pode: Bool { [.authorizedWhenInUse, .authorizedAlways].contains(gerente.authorizationStatus) }

    var semResposta: Bool { gerente.authorizationStatus == .notDetermined }

    func pedirPermissao() async -> Bool {
        guard gerente.authorizationStatus == .notDetermined else { return pode }
        return await withCheckedContinuation { c in
            permissao.append(c)
            gerente.requestWhenInUseAuthorization()
        }
    }

    func agora() async -> (lat: Double, lon: Double)? {
        guard pode else { return nil }
        return await withCheckedContinuation { c in
            leitura.append(c)
            gerente.requestLocation()
        }
    }

    private func mudou() {
        guard gerente.authorizationStatus != .notDetermined else { return }
        let esperando = permissao
        permissao = []
        esperando.forEach { $0.resume(returning: pode) }
    }

    private func leu(_ ponto: (lat: Double, lon: Double)?) {
        let esperando = leitura
        leitura = []
        esperando.forEach { $0.resume(returning: ponto) }
    }
}

extension LocalDoIPhone: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ m: CLLocationManager) { Task { @MainActor in mudou() } }
    nonisolated func locationManager(_ m: CLLocationManager, didFailWithError error: any Error) { Task { @MainActor in leu(nil) } }
    nonisolated func locationManager(_ m: CLLocationManager, didUpdateLocations l: [CLLocation]) {
        let p = l.last.map { (lat: $0.coordinate.latitude, lon: $0.coordinate.longitude) }
        Task { @MainActor in leu(p) }
    }
}
