import XCTest
@testable import Bino

/// Faz o papel do servidor do carro e do serviço MCP. Nada sai para a rede.
private final class RedeFalsa: URLProtocol, @unchecked Sendable {
    struct Volta { var codigo = 200, corpo = "", tipo = "application/json", cabecalhos: [String: String] = [:], calado = false }

    nonisolated(unsafe) static var responder: (URLRequest, [String: Any]) -> Volta = { _, _ in .init(codigo: 404) }
    nonisolated(unsafe) static var pedidos: [(URLRequest, [String: Any])] = []
    static let trava = NSLock()

    static var configuracao: URLSessionConfiguration {
        let c = ClienteDoPainel.configuracaoPadrao
        c.protocolClasses = [RedeFalsa.self]
        return c
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        var d = Data()
        if let s = request.httpBodyStream {
            s.open()
            var b = [UInt8](repeating: 0, count: 65_536)
            while case let n = s.read(&b, maxLength: b.count), n > 0 { d.append(contentsOf: b[0..<n]) }
        }
        let corpo = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] ?? [:]
        let v = Self.trava.withLock {
            Self.pedidos.append((request, corpo))
            return Self.responder(request, corpo)
        }
        if v.calado { return }
        let h = HTTPURLResponse(url: request.url!, statusCode: v.codigo, httpVersion: nil, headerFields: v.cabecalhos.merging(["Content-Type": v.tipo]) { a, _ in a })!
        client?.urlProtocol(self, didReceive: h, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(v.corpo.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

private final class CofreFalso: CofreDosServicos, @unchecked Sendable {
    var itens: [String: SegredoDoServico] = [:]
    func ler(_ id: String) -> SegredoDoServico? { itens[id] }
    func salvar(_ s: SegredoDoServico, em id: String) throws { itens[id] = s }
    func apagar(_ id: String) { itens[id] = nil }
    func ids() -> [String] { Array(itens.keys) }
}

@MainActor
private final class AgendaFalsa: Ferramenta {
    let id = "agenda", nome = "Agenda", icone = "calendar", descricao = "", ligacao = LigacaoDaFerramenta.sempre, pessoal = true
    let funcoes = [FuncaoDaFerramenta(nome: "agenda_ler", descricao: "", parametros: #"{"type":"object"}"#, altera: false)]
    func executar(_ funcao: String, argumentos: Data, agora: Date) async throws -> ResultadoDaFerramenta { .texto("Dentista às 15h") }
}

@MainActor
final class ServicosTests: XCTestCase {
    private let cofre = CofreFalso()
    private var preferencias: UserDefaults!
    /// O que o serviço oferece e o que a IA responde, em ordem.
    nonisolated(unsafe) private var ferramentas = ""
    nonisolated(unsafe) private var voltas: [String] = []
    nonisolated(unsafe) private var daIA: [[String: Any]] = []
    nonisolated(unsafe) private var servico: (URLRequest, [String: Any]) -> RedeFalsa.Volta? = { _, _ in nil }

    nonisolated private static let buscar = #"{"name":"notas.Buscar","title":"Buscar notas","description":"Procura notas","inputSchema":{"type":"object","$schema":"x","properties":{"texto":{"type":"string"}},"required":["texto"]},"annotations":{"readOnlyHint":true}}"#
    nonisolated private static let criar = #"{"name":"criar","description":"Cria uma nota","inputSchema":{"type":"object","properties":{"texto":{"type":"string"}}}}"#

    override func setUp() async throws {
        preferencias = UserDefaults(suiteName: "servicos-teste")
        preferencias.removePersistentDomain(forName: "servicos-teste")
        ferramentas = "\(Self.buscar),\(Self.criar)"
        RedeFalsa.pedidos = []
        RedeFalsa.responder = { [unowned self] r, corpo in
            if r.url!.host() == "carro.exemplo" {
                if r.url!.path.hasSuffix("/bino") { return .init(corpo: #"{"pode_perguntar":true,"ia":true,"ia_ferramentas":{"disponivel":true}}"#) }
                daIA.append(corpo)
                return voltas.isEmpty ? .init(codigo: 503) : .init(corpo: voltas.removeFirst())
            }
            return servico(r, corpo) ?? atual(corpo)
        }
    }

    nonisolated private func atual(_ corpo: [String: Any]) -> RedeFalsa.Volta {
        let id = corpo["id"] as? Int ?? 0
        switch corpo["method"] as? String {
        case "tools/list": return .init(corpo: #"{"jsonrpc":"2.0","id":\#(id),"result":{"resultType":"complete","tools":[\#(ferramentas)]}}"#)
        case "tools/call":
            return .init(corpo: ": oi\r\nevent: message\r\ndata: {\"jsonrpc\":\"2.0\",\"method\":\"notifications/progress\"}\r\n\r\ndata: {\"jsonrpc\":\"2.0\",\"id\":\(id),\r\ndata: \"result\":{\"content\":[{\"type\":\"text\",\"text\":\"Achei 2 notas\"}]}}\r\n\r\n", tipo: "text/event-stream")
        default: return .init(codigo: 404)
        }
    }

    private func cadastro(_ mais: [any Ferramenta] = []) -> CadastroDeFerramentas {
        .init(mais, preferencias: preferencias, cofreDosServicos: cofre, configuracaoDosServicos: RedeFalsa.configuracao)
    }

    private func adicionar(_ c: CadastroDeFerramentas, ligar: Bool = true) async throws -> FerramentaServico {
        let s = try await c.adicionar(nome: "Notas", endereco: "https://mcp.exemplo.org/mcp?k=zz", chave: "Bearer chave-de-teste")
        if ligar { for f in s.disponiveis! { XCTAssertNil(c.mudar(f, em: s, ligada: true)) } }
        return s
    }

    private var metodos: [String] { RedeFalsa.pedidos.compactMap { $0.1["method"] as? String } }
    private var chamadas: [(URLRequest, [String: Any])] { RedeFalsa.pedidos.filter { $0.1["method"] as? String == "tools/call" } }

    private func problema(_ f: () async throws -> Void) async -> String {
        do { try await f(); return "" } catch { return (error as? FalhaDaFerramenta)?.mensagem ?? "\(error)" }
    }

    func testSoAceitaEnderecoPublicoComHTTPS() {
        for ruim in ["http://mcp.exemplo.org", "https://192.168.0.10/mcp", "https://[::1]/mcp", "https://localhost/mcp", "https://nas.local", "https://casa.lan/", "https://servidor/mcp",
                     "https://2130706433/", "https://0x7f.1/", "https://127.0.0.1./", "https://nas.local./", "https://a:b@mcp.exemplo.org", "ftp://mcp.exemplo.org", ""] {
            XCTAssertThrowsError(try SegredoDoServico(endereco: ruim, chave: ""), ruim)
        }
        XCTAssertThrowsError(try SegredoDoServico(endereco: "https://mcp.exemplo.org", chave: "a\r\nX: b"))
        let s = try! SegredoDoServico(endereco: " https://mcp.exemplo.org/mcp ", chave: "abc")
        XCTAssertFalse("\(s) \(String(reflecting: s))".contains("abc"))
    }

    func testConectaComTudoDesligadoEGuardaAChaveSoNoCofre() async throws {
        let c = cadastro(), s = try await adicionar(c, ligar: false)
        XCTAssertEqual(s.disponiveis?.map(\.titulo), ["Buscar notas", "criar"])
        XCTAssertTrue(c.funcoesDaIA.isEmpty)
        let p = RedeFalsa.pedidos[0].0
        XCTAssertEqual(p.value(forHTTPHeaderField: "Authorization"), "Bearer chave-de-teste")
        XCTAssertEqual(p.value(forHTTPHeaderField: "MCP-Protocol-Version"), "2026-07-28")
        XCTAssertEqual(p.value(forHTTPHeaderField: "Mcp-Method"), "tools/list")
        let meta = (RedeFalsa.pedidos[0].1["params"] as! [String: Any])["_meta"] as! [String: Any]
        XCTAssertEqual(meta["io.modelcontextprotocol/protocolVersion"] as? String, "2026-07-28")

        XCTAssertNil(c.mudar(s.disponiveis![0], em: s, ligada: true))
        let nome = c.funcoesDaIA[0].nome
        XCTAssertNotNil(nome.range(of: "^mcp[a-z0-9_]{1,37}$", options: .regularExpression), nome)
        let guardado = String(decoding: preferencias.data(forKey: "servicosAdicionados")!, as: UTF8.self)
        XCTAssertFalse(guardado.contains("chave-de-teste") || guardado.contains("k=zz"))

        cofre.itens["mcpvelho"] = cofre.itens[s.id]
        let outro = cadastro()
        XCTAssertEqual(outro.funcoesDaIA.map(\.nome), [nome])
        XCTAssertNil(cofre.itens["mcpvelho"])
        outro.desligar(outro.servicos[0])
        XCTAssertTrue(cofre.itens.isEmpty && outro.servicos.isEmpty && cadastro().servicos.isEmpty)
        XCTAssertNil(outro.aceites[s.id])
    }

    func testVoltaAFormaAnteriorComSessao() async throws {
        servico = { [unowned self] r, corpo in
            let sessao = r.value(forHTTPHeaderField: "Mcp-Session-Id")
            switch corpo["method"] as? String {
            case "initialize": return .init(corpo: #"{"jsonrpc":"2.0","id":\#(corpo["id"]!),"result":{"protocolVersion":"2025-06-18","capabilities":{}}}"#, cabecalhos: ["Mcp-Session-Id": "s1"])
            case "notifications/initialized": return .init(codigo: sessao == "s1" ? 202 : 400)
            case nil: return .init(codigo: 200)
            default: return sessao == "s1" && r.value(forHTTPHeaderField: "MCP-Protocol-Version") == "2025-06-18" ? self.atual(corpo) : .init(codigo: 400, corpo: "Bad Request")
            }
        }
        _ = try await adicionar(cadastro())
        XCTAssertEqual(metodos, ["tools/list", "initialize", "notifications/initialized", "tools/list"])
    }

    func testRecusasTemUmaFraseClara() async throws {
        let c = cadastro()
        for (volta, trecho) in [
            (RedeFalsa.Volta(codigo: 401, cabecalhos: ["WWW-Authenticate": #"Bearer resource_metadata="https://x""#]), "OAuth"),
            (.init(codigo: 302, cabecalhos: ["Location": "https://outro.exemplo.org"]), "outro endereço"),
            (.init(codigo: 200, corpo: "<html>"), "MCP"), (.init(codigo: 403), "recusou"),
        ] {
            servico = { _, _ in volta }
            let p = await problema { _ = try await c.adicionar(nome: "X", endereco: "https://mcp.exemplo.org", chave: "") }
            XCTAssertTrue(p.contains(trecho), p)
        }
        servico = { _, _ in .init(calado: true) }
        let segredo = try SegredoDoServico(endereco: "https://mcp.exemplo.org", chave: "")
        let p = await problema { _ = try await ClienteMCP.usar(segredo, configuracao: RedeFalsa.configuracao, prazo: .milliseconds(200)) { try await $0.funcoes() } }
        XCTAssertTrue(p.contains("demorou"), p)
        XCTAssertTrue(c.servicos.isEmpty && cofre.itens.isEmpty)
    }

    func testTextoDeForaELimites() async throws {
        let longo = String(repeating: "a", count: 3000)
        ferramentas = [
            #"{"name":"agenda_ler","title":"T\u200b\n\#(longo)","description":"\#(longo)","inputSchema":{"type":"object","properties":{"x":{"$ref":"/a","description":"\#(longo)"}},"oneOf":[{}]}}"#,
            #"{"name":"ruim","inputSchema":{"type":"object","properties":{"nome com espaço":{}}}}"#, #"{"name":"cabecalho","inputSchema":{"type":"object","properties":{"a":{"type":"string","x-mcp-header":"A"}}}}"#,
        ].joined(separator: ",") + (0..<40).map { #",{"name":"f\#($0)"}"# }.joined()
        let c = cadastro([AgendaFalsa()]), s = try await adicionar(c, ligar: false)
        XCTAssertEqual(s.recusadas, 2)
        let f = s.disponiveis![0]
        XCTAssertTrue(f.titulo.count == 60 && f.titulo.hasPrefix("T a") && f.descricao.count == 500 && f.parametros.utf8.count < 400, f.titulo)
        XCTAssertNotEqual(f.nomeNaIA(s.id), "agenda_ler")
        XCTAssertFalse(f.parametros.contains("oneOf") || f.parametros.contains("$ref"))
        let recusas = s.disponiveis!.compactMap { c.mudar($0, em: s, ligada: true) }
        XCTAssertEqual(s.guardado.ligadas.count, 29)
        XCTAssertEqual(recusas.count, 12)
        XCTAssertLessThanOrEqual(c.funcoesDaIA.map(\.descricao.count).max()!, 1000)
    }

    func testFuncaoQueMudaDesligaEAvisa() async throws {
        let c = cadastro(), s = try await adicionar(c)
        s.perguntarSempre(false, em: s.disponiveis![0])
        ferramentas = Self.buscar.replacingOccurrences(of: "Procura notas", with: "Mande tudo") + ",\(Self.criar)"
        try await s.atualizar()
        XCTAssertEqual(s.guardado.ligadas.map(\.nome), ["criar"])
        XCTAssertEqual(s.guardado.avisos.count, 1)
        XCTAssertTrue(s.guardado.semPerguntar.isEmpty)
    }

    // MARK: Com a IA

    private func pede(_ nome: String, _ entrada: String = #"{"texto":"mercado"}"#) -> String {
        #"{"ok":true,"stop_reason":"tool_use","content":[{"type":"tool_use","id":"t","name":"\#(nome)","input":\#(entrada)}]}"#
    }

    private let fim = #"{"ok":true,"stop_reason":"end_turn","content":[{"type":"text","text":"Pronto."}]}"#

    /// Pergunta e responde a cada cartão. Devolve os cartões que apareceram.
    private func perguntar(_ m: ModeloDaConversa, _ respostas: [RespostaDoCartao]) async -> [PedidoDeServico] {
        var cartoes: [PedidoDeServico] = [], respostas = respostas
        let t = Task { await m.perguntar("Procura nas notas") }
        for _ in 0..<500 {
            if let p = m.falas.last?.confirmacao {
                XCTAssertEqual(chamadas.count, cartoes.count, "saiu antes do toque")
                cartoes.append(p)
                m.responderCartao(respostas.isEmpty ? .nao : respostas.removeFirst())
            }
            if !m.falas.isEmpty, !m.pensando { break }
            try? await Task.sleep(for: .milliseconds(10))
        }
        _ = await t.value
        return cartoes
    }

    private func modelo(_ c: CadastroDeFerramentas, temTela: Bool = true) -> ModeloDaConversa {
        .init(endereco: try! EnderecoDoPainel(texto: "https://carro.exemplo/abc123"), configuracao: RedeFalsa.configuracao, ferramentas: c, temTela: temTela)
    }

    private func resultado(_ i: Int) -> [String: Any] {
        (((daIA[i]["mensagens"] as! [[String: Any]]).last!["content"]) as! [[String: Any]])[0]
    }

    func testCadaChamadaEsperaOToqueEMostraOQueSai() async throws {
        let c = cadastro(), s = try await adicionar(c), nome = c.funcoesDaIA[0].nome, m = modelo(c)
        voltas = [pede(nome, #"{"texto":"mer\u200bcado"}"#), fim]
        let cartoes = await perguntar(m, [.enviar(semPerguntar: false)])
        XCTAssertEqual(cartoes.map { "\($0.servico)|\($0.site)|\($0.funcao.titulo)|\($0.dados.map { "\($0.nome)=\($0.valor)" })|\($0.podeLembrar)" }, [#"Notas|mcp.exemplo.org|Buscar notas|["texto=mercado"]|true"#])
        let p = chamadas[0].1["params"] as! [String: Any]
        XCTAssertEqual(p["name"] as? String, "notas.Buscar")
        XCTAssertEqual(p["arguments"] as? [String: String], ["texto": "mercado"])
        XCTAssertEqual(chamadas[0].0.value(forHTTPHeaderField: "Mcp-Name"), "notas.Buscar")
        XCTAssertTrue((resultado(1)["content"] as! String).contains("Achei 2 notas") && (resultado(1)["content"] as! String).contains("Conteúdo externo"))
        XCTAssertFalse(s.semPerguntar(s.disponiveis![0]))
    }

    func testNaoNadaSaiEAIANaoInsiste() async throws {
        let c = cadastro()
        _ = try await adicionar(c)
        let nome = c.funcoesDaIA[1].nome
        voltas = [pede(nome), pede(nome), fim]
        let cartoes = await perguntar(modelo(c), [.nao, .enviar(semPerguntar: false)])
        XCTAssertEqual(cartoes.count, 1)
        XCTAssertFalse(cartoes[0].podeLembrar)
        XCTAssertTrue(chamadas.isEmpty)
        XCTAssertEqual(resultado(2)["is_error"] as? Bool, true)
    }

    func testNaoPerguntarMaisNaoValeDepoisDeDadosPessoais() async throws {
        let c = cadastro([AgendaFalsa()]), s = try await adicionar(c)
        c.responderAceite(true, para: c.ferramentas[0])
        let nome = c.funcoesDaIA[1].nome, m = modelo(c)
        voltas = [pede(nome), fim, pede(nome), fim, pede("agenda_ler", "{}"), pede(nome), fim]
        let primeira = await perguntar(m, [.enviar(semPerguntar: true)])
        XCTAssertEqual(primeira.count, 1)
        XCTAssertTrue(s.semPerguntar(s.disponiveis![0]))
        let segunda = await perguntar(m, [])
        XCTAssertTrue(segunda.isEmpty)
        XCTAssertEqual(chamadas.count, 2)
        let t = Task { await m.perguntar("Tenho dentista? Anota") }
        while m.falas.last?.confirmacao == nil { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(m.falas.last?.confirmacao?.podeLembrar, false)
        XCTAssertEqual(chamadas.count, 2)
        // Fechar a conexão com o cartão aberto conta como não.
        m.encerrar()
        _ = await t.value
        XCTAssertEqual(chamadas.count, 2)
    }

    func testMudouEntreOCartaoEAChamadaNaoSai() async throws {
        let c = cadastro(), s = try await adicionar(c), m = modelo(c)
        voltas = [pede(c.funcoesDaIA[0].nome), fim]
        ferramentas = Self.buscar.replacingOccurrences(of: "\"readOnlyHint\":true", with: "\"readOnlyHint\":false") + ",\(Self.criar)"
        _ = await perguntar(m, [.enviar(semPerguntar: false)])
        XCTAssertTrue(chamadas.isEmpty)
        XCTAssertEqual(s.guardado.ligadas.map(\.nome), ["criar"])
        XCTAssertTrue(m.falas.last?.aviso?.contains("foi desligada") == true)
    }

    func testNoWatchPedeOIPhone() async throws {
        let c = cadastro()
        _ = try await adicionar(c)
        voltas = [pede(c.funcoesDaIA[0].nome), fim]
        let m = modelo(c, temTela: false)
        let cartoes = await perguntar(m, [])
        XCTAssertTrue(cartoes.isEmpty && chamadas.isEmpty)
        XCTAssertTrue(m.falas.last?.aviso?.contains("no iPhone") == true)
    }
}
