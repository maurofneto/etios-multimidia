import Foundation
import MapKit
import Observation

struct Caminho: Equatable, Sendable {
    var km: Double
    var segundos: Double
}

@MainActor
protocol CalculaCaminho: AnyObject {
    func caminho(de: EstadoDoCarro.Posicao, ate: CompromissoDaAgenda) async -> Caminho?
}

/// Mapas da Apple, direto do iPhone. Recebe a partida e o local do compromisso; o título não vai.
final class CaminhoPeloMapas: CalculaCaminho {
    func caminho(de partida: EstadoDoCarro.Posicao, ate c: CompromissoDaAgenda) async -> Caminho? {
        let origem = CLLocationCoordinate2D(latitude: partida.latitude, longitude: partida.longitude)
        guard let destino = await item(c, perto: origem) else { return nil }
        let pedido = MKDirections.Request()
        pedido.source = MKMapItem(placemark: MKPlacemark(coordinate: origem))
        pedido.destination = destino
        pedido.transportType = .automobile
        guard let r = try? await MKDirections(request: pedido).calculateETA() else { return nil }
        return Caminho(km: r.distance / 1000, segundos: r.expectedTravelTime)
    }

    private func item(_ c: CompromissoDaAgenda, perto: CLLocationCoordinate2D) async -> MKMapItem? {
        if let p = c.ponto { return MKMapItem(placemark: MKPlacemark(coordinate: .init(latitude: p.latitude, longitude: p.longitude))) }
        guard let local = c.local else { return nil }
        let busca = MKLocalSearch.Request()
        busca.naturalLanguageQuery = local
        busca.region = MKCoordinateRegion(center: perto, latitudinalMeters: 60_000, longitudinalMeters: 60_000)
        return try? await MKLocalSearch(request: busca).start().mapItems.first
    }
}

/// O próximo compromisso da agenda do iPhone, para o Início.
@MainActor @Observable
final class ModeloDoCompromisso {
    nonisolated static let explicacao = "No Início, o Bino mostra o próximo compromisso. Para calcular km e minutos, o local dele e a posição do carro ou do iPhone vão ao Mapas da Apple."

    private(set) var proximo: CompromissoDaAgenda?
    private(set) var caminho: Caminho?
    /// Falta só a permissão de localização do iPhone para calcular o caminho.
    private(set) var podePedirLocal = false

    @ObservationIgnored private let agenda: () -> FerramentaAgenda?
    @ObservationIgnored private let mapas: any CalculaCaminho
    @ObservationIgnored private let local: any LocalAproximado
    @ObservationIgnored private var calculado: (quando: Date, de: EstadoDoCarro.Posicao, para: CompromissoDaAgenda)?
    @ObservationIgnored private var calculando = false

    init(agenda: @escaping () -> FerramentaAgenda?, mapas: any CalculaCaminho = CaminhoPeloMapas(), local: any LocalAproximado = LocalDoIPhone(preciso: true)) {
        (self.agenda, self.mapas, self.local) = (agenda, mapas, local)
    }

    func atualizar(carro: EstadoDoCarro.Localizacao?, agora: Date = .now) async {
        let novo = agenda()?.proximo(agora: agora)
        if novo != proximo { (proximo, caminho, calculado) = (novo, nil, nil) }
        podePedirLocal = false
        guard !calculando, let novo, novo.local != nil else { return }
        calculando = true
        defer { calculando = false }
        let partida: EstadoDoCarro.Posicao
        if case .parado(let p) = carro {
            partida = p
        } else if local.semResposta {
            return podePedirLocal = true
        } else if let p = await local.agora() {
            partida = .init(latitude: p.lat, longitude: p.lon)
        } else {
            return caminho = nil
        }
        if let calculado, calculado.para == novo, agora.timeIntervalSince(calculado.quando) < 300, Self.metros(calculado.de, partida) < 500 { return }
        let achado = await mapas.caminho(de: partida, ate: novo)
        guard proximo == novo else { return }
        (caminho, calculado) = (achado, (agora, partida, novo))
    }

    func pedirLocal() async {
        _ = await local.pedirPermissao()
        await atualizar(carro: nil)
    }

    private static func metros(_ a: EstadoDoCarro.Posicao, _ b: EstadoDoCarro.Posicao) -> Double {
        CLLocation(latitude: a.latitude, longitude: a.longitude).distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
    }
}
