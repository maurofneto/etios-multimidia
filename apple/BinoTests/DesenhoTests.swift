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
}
