import SwiftUI
import XCTest
@testable import Bino

@MainActor
final class DesenhoTests: XCTestCase {
    private let endereco = try! EnderecoDoPainel(texto: "https://carro.exemplo/abc123")

    override func setUp() async throws { ServidorFalso.pedidos = [] }

    private func json<T: Decodable>(_ tipo: T.Type, _ texto: String) throws -> T { try JSONDecoder().decode(tipo, from: Data(texto.utf8)) }

    func testAtalhosGuardados() {
        XCTAssertEqual(Atalho.ler(Atalho.padrao).count, 4)
        XCTAssertEqual(Atalho.ler("tanque,nada,tanque,saude"), [.tanque, .saude], "sem repetir e sem o que não existe")
        XCTAssertEqual(Atalho.ler("destino,abastecer,musica,tanque,saude").count, Atalho.maximo)
        XCTAssertEqual(Atalho.ler(""), [], "quem tirou todos fica sem nenhum")
        XCTAssertEqual(Atalho.ler(Atalho.escrever([.central, .destino])), [.central, .destino])
    }

    func testDiasComEsemViagem() throws {
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let agora = Date(timeIntervalSince1970: 1_790_000_000)
        var e = EstadoDoCarro()
        XCTAssertNil(e.dias(ate: agora, calendario: calendario), "sem lista não é o mesmo que zero")
        e.viagens = [.init(inicio: agora, km: 5), .init(inicio: agora.addingTimeInterval(-60), km: 2), .init(inicio: agora.addingTimeInterval(-2 * 86400), km: 9),
                     .init(inicio: agora.addingTimeInterval(-9 * 86400), km: 50)]
        XCTAssertEqual(e.dias(ate: agora, calendario: calendario)?.map(\.km), [0, 0, 0, 0, 9, 0, 7])
    }

    func testViagemComDadosDoServidorENadaDeDestinoNoArquivo() throws {
        var e = EstadoDoCarro()
        e.aplicar(try json(Resposta.Viagens.self, #"{"viagens":[{"ini":1000,"fim":4600,"km":30,"kml":10.5,"custo":12.3,"destino":"Casa"},{"ini":1000,"km":2,"kml":null}]}"#))
        XCTAssertEqual(e.viagens?[0].velocidadeMedia, 30)
        XCTAssertEqual(e.viagens?[0].destino, "Casa")
        XCTAssertNil(e.viagens?[1].velocidadeMedia)
        let guardado = try JSONEncoder().encode(e)
        XCTAssertFalse(String(decoding: guardado, as: UTF8.self).contains("Casa"))
        XCTAssertEqual(try JSONDecoder().decode(EstadoDoCarro.self, from: guardado).viagens?[0].custo, 12.3)
    }

    func testReservaELitrosSoComCapacidade() throws {
        var e = EstadoDoCarro()
        e.nivelDoTanque = 0.5
        XCTAssertNil(e.marcaDaReserva)
        XCTAssertNil(e.litrosNoTanque)
        e.aplicar(try json(Resposta.Consumo.self, #"{"base":10,"autonomia":200,"capacidade":45,"reserva":3}"#))
        XCTAssertEqual(try XCTUnwrap(e.marcaDaReserva), 3.0 / 45, accuracy: 0.0001)
        XCTAssertEqual(e.litrosNoTanque, 22.5)
    }

    func testComandoDoAtalho() async {
        let m = ModeloDeComandos(endereco: endereco, configuracao: ServidorFalso.configuracao, consulta: .milliseconds(1))
        ServidorFalso.responder = { p in .success((200, p.url!.path.hasSuffix("c1") ? #"{"id":"c1","estado":"feito"}"# : #"{"id":"c1","estado":"aguardando"}"#)) }
        await m.enviar(.midia_alternar)
        XCTAssertEqual(m.ultimo?.envio, .terminou(.feito))
        XCTAssertFalse(m.ocupado)
        ServidorFalso.responder = { _ in .success((403, "{}")) }
        await m.enviar(.tema_escuro)
        guard case .problema(let texto) = m.ultimo?.envio else { return XCTFail("devia explicar a recusa") }
        XCTAssertTrue(texto.contains("comandos"))
    }

    func testTocarNaAbaAbertaVoltaAoComeco() {
        let n = Navegacao()
        n.abrirNoCarro(.saude)
        XCTAssertEqual(n.noCarro, [.saude])
        n.escolher(.carro)
        XCTAssertEqual(n.noCarro, [])
        n.noInicio = [.tanque]
        n.escolher(.inicio)
        XCTAssertEqual(n.noInicio, [.tanque], "mudar de aba guarda onde a pessoa estava")
    }

    func testLinhaDoBino() {
        for i in 0..<LinhaDoBino.pontos {
            XCTAssertEqual(LinhaDoBino.ponto(i, .parado, 1).altura, 4)
            for estado in [LinhaDoBino.Estado.parado, .ouvindo, .pensando, .falando] {
                for t in [nil, 0.3, 12.7] {
                    let p = LinhaDoBino.ponto(i, estado, t)
                    XCTAssertTrue((4...40).contains(p.altura) && (0.09...1).contains(p.opacidade), "\(estado) \(i)")
                }
            }
        }
        XCTAssertGreaterThan((0..<LinhaDoBino.pontos).map { LinhaDoBino.ponto($0, .ouvindo, nil).altura }.max()!, 12, "sem movimento, ouvir ainda parece onda")
    }

    func testManutencaoEmBarra() throws {
        var e = EstadoDoCarro()
        e.aplicar(try json(Resposta.Manutencoes.self, #"{"itens":[{"nome":"Óleo","status":"logo","falta_km":500,"cada_km":10000,"falta_dias":300,"cada_meses":12},{"nome":"Pneus","status":"vencido","falta_km":-200,"cada_km":10000},{"nome":"Sem prazo","status":"ok","falta_km":900}]}"#))
        let itens = try XCTUnwrap(e.manutencao?.itens)
        XCTAssertEqual(try XCTUnwrap(itens[0].usado), 0.95, accuracy: 0.001, "vale o prazo mais perto de vencer")
        XCTAssertEqual(itens[1].usado, 1)
        XCTAssertNil(itens[2].usado)
    }

    /// Parado com a rota ainda aberta na central, o Início volta aos atalhos depois de um minuto.
    @MainActor func testParadoSaiDaEstrada() async {
        defer { ServidorFalso.responder = { _ in .success((404, "")) } }
        let cofre = CofreNaMemoria(), agora = Date.now
        cofre.salvo = try? EnderecoDoPainel(texto: "https://carro.exemplo/abc123")
        let preferencias = UserDefaults(suiteName: "na-estrada-teste")!
        preferencias.removePersistentDomain(forName: "na-estrada-teste")
        let arquivo = ArquivoDaUltimaLeitura(url: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        nonisolated(unsafe) var velocidade = 0
        ServidorFalso.responder = { r in
            let t = Date.now.timeIntervalSince1970
            switch r.url!.lastPathComponent {
            case "ultima": return .success((200, "{\"total\":1,\"recebido\":\(t),\"agora\":\(t),\"dados\":{\"kd\":\"\(velocidade)\"}}"))
            case "agora": return .success((200, "{\"agora\":\(t),\"lido\":\(t),\"rota\":{\"destino\":\"Dentista\",\"km_total\":14,\"km_faltam\":8,\"chegada\":null},\"musica\":null}"))
            default: return .success((404, ""))
            }
        }
        let m = ModeloDoInicio(cofre: cofre, cofrePendente: CofreNaMemoria(), preferencias: preferencias, arquivo: arquivo, configuracao: ServidorFalso.configuracao, servidorDeFabrica: nil)
        await m.atualizar(completo: true)
        await m.agora?.atualizar()
        XCTAssertNotNil(m.agora?.rota(em: .now))
        XCTAssertFalse(m.naEstrada(em: .now), "rota aberta não é movimento")

        velocidade = 40
        await m.atualizar()
        XCTAssertTrue(m.naEstrada(em: .now))
        velocidade = 0
        await m.atualizar()
        XCTAssertTrue(m.naEstrada(em: agora.addingTimeInterval(30)), "semáforo")
        XCTAssertFalse(m.naEstrada(em: agora.addingTimeInterval(75)))
    }

    func testResumoGeralEViagemCorrespondente() throws {
        let d = try json(Direcao.self, #"{"viagens":[{"id":"a","inicio":1150,"fim":4000,"km":30,"medida":true,"freadas":1,"arrancadas":0},{"id":"b","inicio":9000,"fim":9900,"km":10,"medida":true,"freadas":2,"arrancadas":1},{"id":"c","inicio":20000,"fim":20900,"km":50,"medida":false}]}"#)
        let g = try XCTUnwrap(d.geral(em: Date(timeIntervalSince1970: 30_000)))
        XCTAssertEqual(g, .init(palavra: "Suave", frase: "3 freadas fortes na semana", antigo: false))
        XCTAssertEqual(d.geral(em: Date(timeIntervalSince1970: 9_000_000))?.antigo, true)
        func v(_ i: Double, _ f: Double) -> EstadoDoCarro.Viagem { .init(inicio: Date(timeIntervalSince1970: i), km: 1, fim: Date(timeIntervalSince1970: f)) }
        XCTAssertEqual(d.viagem(de: v(1000, 3990))?.id, "a")
        XCTAssertNil(d.viagem(de: v(5000, 6000)))
        XCTAssertNil(try json(Direcao.self, #"{"viagens":[{"id":"c","inicio":1,"fim":2,"medida":false}]}"#).geral(em: .now))
    }

    func testAutonomiaCheia() {
        var e = EstadoDoCarro()
        XCTAssertNil(e.autonomiaCheio)
        (e.capacidadeDoTanque, e.reservaDoTanque, e.kmPorLitro) = (45, 5, 10)
        XCTAssertEqual(e.autonomiaCheio, 400)
    }

    func testPodeRodar() {
        var e = EstadoDoCarro()
        XCTAssertEqual(e.podeRodar, Textos.semDado)
        func com(_ s: Manutencao.Status) -> Manutencao { Manutencao(itens: [.init(nome: "Óleo", status: s)]) }
        e.manutencao = com(.logo)
        XCTAssertEqual(e.podeRodar, "Pode rodar")
        e.motorC = 112
        XCTAssertEqual(e.podeRodar, "Precisa de atenção")
        (e.motorC, e.manutencao) = (90, com(.vencido))
        XCTAssertEqual(e.podeRodar, "Precisa de atenção")
    }

    /// O tanque esvazia de cima para baixo: com 60%, o meio está cheio e o alto, vazio.
    @MainActor func testTanqueEsvazia() throws {
        var e = EstadoDoCarro()
        e.nivelDoTanque = 0.6
        let r = ImageRenderer(content: TanqueDesenhado(estado: e, altura: 100).environment(\.colorScheme, .dark))
        let imagem = try XCTUnwrap(r.cgImage)
        func brilho(_ altura: Double) throws -> Int {
            var p = [UInt8](repeating: 0, count: 4)
            let c = try XCTUnwrap(CGContext(data: &p, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            let (l, a) = (Double(imagem.width), Double(imagem.height))
            c.draw(imagem, in: CGRect(x: -l / 2, y: -a * altura, width: l, height: a))
            return Int(p[0])
        }
        let (alto, meio, baixo) = (try brilho(0.75), try brilho(0.4), try brilho(0.1))
        XCTAssertLessThan(alto, 100)
        XCTAssertGreaterThan(meio, 180)
        XCTAssertGreaterThan(baixo, 180)
    }

    func testDuracao() {
        XCTAssertEqual([10, 540, 3600, 5100].map(Textos.duracao), ["menos de 1 min", "9 min", "1h00", "1h25"])
    }
}

@MainActor
final class AgoraTests: XCTestCase {
    private let endereco = try! EnderecoDoPainel(texto: "https://carro.exemplo/abc123")

    override func tearDown() { ServidorFalso.responder = { _ in .success((404, "")) } }

    func testRotaEMusica() async throws {
        let agora = Date(timeIntervalSince1970: 50_000)
        ServidorFalso.responder = { _ in .success((200, #"{"agora":1000,"lido":990,"rota":{"destino":"Dentista","km_total":14.0,"km_faltam":6.0,"chegada":1540},"musica":{"titulo":"Rádio","artista":null,"tocando":true,"duracao_s":100,"posicao_s":88}}"#)) }
        let m = ModeloDoAgora(endereco: endereco, configuracao: ServidorFalso.configuracao)
        await m.atualizar(recebidaEm: agora)
        XCTAssertEqual(try XCTUnwrap(m.rota(em: agora)?.percorrido), 8.0 / 14, accuracy: 0.001)
        XCTAssertEqual(m.posicao(em: agora), 98, "10 s desde que o painel mediu")
        XCTAssertEqual(m.posicao(em: agora.addingTimeInterval(20)), 100, "não passa do fim")
        XCTAssertNotNil(m.musica(em: agora.addingTimeInterval(79)))
        XCTAssertNil(m.musica(em: agora.addingTimeInterval(81)), "leitura velha some")
        XCTAssertNil(m.rota(em: agora.addingTimeInterval(81)))

        ServidorFalso.responder = { _ in .success((404, "")) }
        await m.atualizar(recebidaEm: agora)
        XCTAssertNil(m.rota(em: agora))
        XCTAssertNil(m.musica(em: agora))
    }

    func testSemRotaNemMusica() async {
        ServidorFalso.responder = { _ in .success((200, #"{"agora":1000,"lido":null,"rota":null,"musica":null}"#)) }
        let m = ModeloDoAgora(endereco: endereco, configuracao: ServidorFalso.configuracao)
        await m.atualizar()
        XCTAssertNil(m.rota(em: .now))
        XCTAssertNil(m.musica(em: .now))
    }

    private final class Agenda: Calendario {
        var lista: [CompromissoDaAgenda] = []
        var podeEventos = true, podeLembretes = false
        func pedirEventos() async -> Bool { true }
        func pedirLembretes() async -> Bool { false }
        func eventos(de: Date, ate: Date) -> [CompromissoDaAgenda] { lista.filter { ($0.fim ?? $0.inicio) > de && $0.inicio < ate } }
        func criarEvento(_ r: RascunhoDaFerramenta) throws {}
        func listas() -> [String] { [] }
        func itensAbertos() async -> [ItemDaLista] { [] }
        func criarLembrete(_ r: RascunhoDaFerramenta) throws {}
    }

    private final class Local: LocalAproximado {
        var semResposta = true
        func pedirPermissao() async -> Bool { semResposta = false; return true }
        func agora() async -> (lat: Double, lon: Double)? { semResposta ? nil : (1, 1) }
    }

    private final class Mapas: CalculaCaminho {
        var pedidos: [(EstadoDoCarro.Posicao, String?)] = []
        func caminho(de: EstadoDoCarro.Posicao, ate: CompromissoDaAgenda) async -> Caminho? {
            pedidos.append((de, ate.local))
            return Caminho(km: 14, segundos: 1560)
        }
    }

    func testCompromisso() async {
        let agora = Date.now, agenda = Agenda(), local = Local(), mapas = Mapas()
        agenda.lista = [
            .init(titulo: "Começou", inicio: agora.addingTimeInterval(-600), diaInteiro: false, fim: agora.addingTimeInterval(600), local: "Lá"),
            .init(titulo: "Feriado", inicio: agora.addingTimeInterval(60), diaInteiro: true),
            .init(titulo: "Dentista", inicio: agora.addingTimeInterval(3600), diaInteiro: false, local: "Rua Exemplo, 10 https://reuniao.exemplo/x"),
        ]
        let ferramenta = FerramentaAgenda(calendario: agenda)
        var ligada = true
        let m = ModeloDoCompromisso(agenda: { ligada ? ferramenta : nil }, mapas: mapas, local: local)

        await m.atualizar(carro: .parado(.init(latitude: 2, longitude: 2)), agora: agora)
        XCTAssertEqual(m.proximo?.titulo, "Dentista")
        XCTAssertEqual(m.caminho, .init(km: 14, segundos: 1560))
        XCTAssertEqual(mapas.pedidos.first?.1, "Rua Exemplo, 10", "o link não vai ao mapa")
        await m.atualizar(carro: .parado(.init(latitude: 2, longitude: 2)), agora: agora.addingTimeInterval(60))
        XCTAssertEqual(mapas.pedidos.count, 1, "não repete a conta a cada leitura")

        await m.atualizar(carro: .andando, agora: agora)
        XCTAssertTrue(m.podePedirLocal, "a permissão só é pedida com um toque")
        await m.pedirLocal()
        XCTAssertFalse(m.podePedirLocal)
        XCTAssertEqual(mapas.pedidos.last?.0, .init(latitude: 1, longitude: 1))

        ligada = false
        await m.atualizar(carro: nil, agora: agora)
        XCTAssertNil(m.proximo)
        XCTAssertNil(m.caminho)
    }

    func testCompromissoSemLocal() async {
        let agora = Date.now, agenda = Agenda(), mapas = Mapas()
        agenda.lista = [.init(titulo: "Ligar", inicio: agora.addingTimeInterval(600), diaInteiro: false)]
        let ferramenta = FerramentaAgenda(calendario: agenda)
        let m = ModeloDoCompromisso(agenda: { ferramenta }, mapas: mapas, local: Local())
        await m.atualizar(carro: .parado(.init(latitude: 2, longitude: 2)), agora: agora)
        XCTAssertEqual(m.proximo?.titulo, "Ligar")
        XCTAssertNil(m.caminho)
        XCTAssertTrue(mapas.pedidos.isEmpty)
    }
}

private final class CofreNaMemoria: CofreDoEndereco, @unchecked Sendable {
    var salvo: EnderecoDoPainel?
    func ler() throws -> EnderecoDoPainel? { salvo }
    func salvar(_ e: EnderecoDoPainel) throws { salvo = e }
    func apagar() throws { salvo = nil }
}
