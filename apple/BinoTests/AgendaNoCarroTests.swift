import XCTest
@testable import Bino

@MainActor
final class AgendaNoCarroTests: XCTestCase {
    private final class CalendarioFalso: Calendario {
        var podeEventos = true, podeLembretes = false
        var agenda: [CompromissoDaAgenda] = []
        func pedirEventos() async -> Bool { podeEventos }
        func pedirLembretes() async -> Bool { false }
        func eventos(de: Date, ate: Date) -> [CompromissoDaAgenda] { agenda }
        func criarEvento(_ r: RascunhoDaFerramenta) throws {}
        func listas() -> [String] { [] }
        func itensAbertos() async -> [ItemDaLista] { [] }
        func criarLembrete(_ r: RascunhoDaFerramenta) throws {}
    }

    private let agora = Date(timeIntervalSince1970: 1_798_000_000)
    private let endereco = try! EnderecoDoPainel(texto: "https://carro.exemplo/abc123")
    private let calendario = CalendarioFalso()
    private var preferencias: UserDefaults!
    nonisolated(unsafe) private var corpos: [[String: Any]] = []
    nonisolated(unsafe) private var situacao = 200

    override func setUp() async throws {
        preferencias = UserDefaults(suiteName: "agenda-no-carro-teste")
        preferencias.removePersistentDomain(forName: "agenda-no-carro-teste")
        calendario.agenda = [.init(titulo: "Reunião", inicio: agora.addingTimeInterval(3600), diaInteiro: false)]
        ServidorFalso.responder = { [self] p in
            XCTAssertEqual(p.url?.path, "/abc123/v3/bino/agenda")
            corpos.append((try? JSONSerialization.jsonObject(with: p.corpoLido)) as? [String: Any] ?? [:])
            return .success((situacao, #"{"ok":true,"recebidos":1}"#))
        }
    }

    private func nova() -> AgendaNoCarro {
        let a = AgendaNoCarro(calendario: calendario, preferencias: preferencias)
        a.usar(endereco, configuracao: ServidorFalso.configuracao)
        return a
    }

    private func ligada() -> AgendaNoCarro {
        preferencias.set(true, forKey: "agendaNoCarro")
        return nova()
    }

    func testSemOToqueNadaSai() async {
        await nova().sincronizar(forcar: true, agora: agora)
        XCTAssertTrue(corpos.isEmpty)
    }

    func testSoReenviaQuandoMudaOuAoVoltar() async {
        let a = ligada()
        await a.sincronizar(agora: agora)
        await a.sincronizar(agora: agora)
        XCTAssertEqual(corpos.count, 1)
        await a.sincronizar(forcar: true, agora: agora)
        XCTAssertEqual(corpos.count, 2)
        calendario.agenda = []
        await a.sincronizar(agora: agora)
        XCTAssertEqual(corpos.count, 3)
        XCTAssertEqual((corpos[2]["eventos"] as? [Any])?.count, 0)
        XCTAssertEqual(corpos[2]["ligado"] as? Bool, true)
    }

    func testDesligarApagaMesmoDepoisDeUmaFalha() async {
        let a = ligada()
        await a.sincronizar(agora: agora)
        preferencias.set(false, forKey: "agendaNoCarro")
        situacao = 503
        await nova().sincronizar(agora: agora)
        situacao = 200
        await nova().sincronizar(agora: agora)
        XCTAssertEqual(corpos.map { $0["ligado"] as? Bool }, [true, false, false])
        await nova().sincronizar(forcar: true, agora: agora)
        XCTAssertEqual(corpos.count, 3, "já apagada")
    }

    func testPainelSemARotaEsperaParaTentarDeNovo() async {
        situacao = 404
        let a = ligada()
        await a.sincronizar(agora: agora)
        await a.sincronizar(agora: agora.addingTimeInterval(60))
        XCTAssertEqual(corpos.count, 1)
        await a.sincronizar(agora: agora.addingTimeInterval(301))
        XCTAssertEqual(corpos.count, 2)
        XCTAssertTrue(a.mostrar)
    }

    func testOutroPerfilComecaDesligado() async {
        let a = ligada()
        await a.sincronizar(agora: agora)
        a.esquecer(apagando: false)
        a.usar(endereco, configuracao: ServidorFalso.configuracao)
        await a.sincronizar(forcar: true, agora: agora)
        XCTAssertFalse(a.mostrar)
        XCTAssertEqual(corpos.count, 1)
    }

    func testFormatoLimitesELinks() {
        var lista = (0..<50).map { CompromissoDaAgenda(titulo: String(repeating: "a", count: 200), inicio: agora.addingTimeInterval(Double(50 - $0) * 60), diaInteiro: false) }
        lista.append(.init(titulo: "Passou", inicio: agora.addingTimeInterval(-7200), diaInteiro: false, fim: agora.addingTimeInterval(-3600)))
        let e = AgendaNoCarro.eventos(lista, agora: agora)
        XCTAssertEqual(e.count, 40)
        XCTAssertEqual(e.map(\.ini), e.map(\.ini).sorted())
        XCTAssertEqual(e[0].titulo.count, 80)
        let limpo = AgendaNoCarro.eventos([.init(titulo: "Médico", inicio: agora, diaInteiro: false, fim: agora.addingTimeInterval(60), local: "Sala 2\nhttps://reuniao.exemplo.com/j/123?pwd=abc pessoa@exemplo.com")], agora: agora)
        XCTAssertEqual(limpo, [.init(ini: 1_798_000_000, fim: 1_798_000_060, dia_todo: false, titulo: "Médico", local: "Sala 2")])
        XCTAssertEqual(AgendaNoCarro.eventos([.init(titulo: "https://exemplo.com/x", inicio: agora, diaInteiro: false)], agora: agora)[0].titulo, "Compromisso")
    }
}

private extension URLRequest {
    /// O URLProtocol entrega o corpo como fluxo.
    var corpoLido: Data {
        guard let s = httpBodyStream else { return httpBody ?? Data() }
        s.open()
        defer { s.close() }
        var tudo = Data(), b = [UInt8](repeating: 0, count: 4096)
        while case let n = s.read(&b, maxLength: b.count), n > 0 { tudo.append(contentsOf: b.prefix(n)) }
        return tudo
    }
}
