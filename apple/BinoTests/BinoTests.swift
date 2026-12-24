import SceneKit
import XCTest
@testable import Bino

final class EnderecoTests: XCTestCase {
    func testAceitaVariacoes() throws {
        for texto in ["https://carro.exemplo/abc123", "https://carro.exemplo/abc123/", "https://carro.exemplo/abc123/v3",
                      " https://CARRO.exemplo/abc123/v3/ \n", "HTTPS://carro.exemplo/abc123?x=1#y"] {
            XCTAssertEqual(try EnderecoDoPainel(texto: texto).segredo, "https://carro.exemplo/abc123", texto)
        }
        XCTAssertEqual(try EnderecoDoPainel(texto: "https://carro.exemplo:8443/a%2Fb").segredo, "https://carro.exemplo:8443/a%2Fb")
        XCTAssertEqual(try EnderecoDoPainel(texto: "http://127.0.0.1:8090/abc").segredo, "http://127.0.0.1:8090/abc")
    }

    func testRecusa() {
        let casos: [(String, EnderecoDoPainel.Invalido)] = [
            ("  ", .vazio), ("http://carro.exemplo/abc", .semHTTPS), ("ftp://carro.exemplo/abc", .semHTTPS),
            ("http://localhost.exemplo/abc", .semHTTPS), ("https://carro.exemplo", .formato), ("https://carro.exemplo/", .formato),
            ("https://carro.exemplo/torque/abc", .formato), ("https://carro.exemplo/abc/v3/ajustes", .formato),
            ("https://u:s@carro.exemplo/abc", .formato), ("https://carro.exemplo/..", .formato), ("abc", .formato),
        ]
        for (texto, esperado) in casos {
            XCTAssertThrowsError(try EnderecoDoPainel(texto: texto), texto) { XCTAssertEqual($0 as? EnderecoDoPainel.Invalido, esperado, texto) }
        }
    }

    func testNuncaApareceEmTexto() throws {
        let e = try EnderecoDoPainel(texto: "https://carro.exemplo/abc123")
        var despejo = ""
        dump(e, to: &despejo)
        for texto in ["\(e)", String(reflecting: e), despejo] { XCTAssertFalse(texto.contains("abc123") || texto.contains("carro.exemplo")) }
    }

    func testRotasFixas() {
        XCTAssertEqual(Set(RotaDoPainel.allCases.map(\.rawValue)),
                       ["ultima", "v3/tanque", "v3/consumo", "v3/ajustes", "v3/viagens", "v3/manutencao", "v3/abastecimentos"])
    }
}

final class ConviteTests: XCTestCase {
    func testQRValido() throws {
        let c = try ConviteDeLigacao(qr: "HTTPS://Carro.Exemplo:8443/parear/abcd1234")
        XCTAssertEqual(c.servidor, "carro.exemplo:8443")
        XCTAssertEqual(c.url?.absoluteString, "https://carro.exemplo:8443/parear/ABCD1234")
        XCTAssertEqual(c.endereco(comToken: "token_novo-1")?.segredo, "https://carro.exemplo:8443/token_novo-1")
        for ruim in ["", "curto", "a/b/c/d/e/f", "com espaço", "..%2F..%2Fabc"] { XCTAssertNil(c.endereco(comToken: ruim), ruim) }
    }

    func testQRDeOutraCoisa() {
        for qr in ["", "texto", "WIFI:S:casa;;", "http://carro.exemplo/parear/ABCD1234", "https://carro.exemplo/parear/ABCD123",
                   "https://carro.exemplo/parear/ABCD12345", "https://carro.exemplo/parear/012345", "https://carro.exemplo/parear/ABCD-123", "https://carro.exemplo/parear/ABCD1234/",
                   "https://carro.exemplo//parear/ABCD1234", "https://carro.exemplo/x/parear/ABCD1234", "https://carro.exemplo/PAREAR/ABCD1234",
                   "https://carro.exemplo/parear/ABCD1234?a=1", "https://carro.exemplo/parear/ABCD1234#a", "https://u:s@carro.exemplo/parear/ABCD1234",
                   "https://carro.exemplo/parear/ÁBCD1234", "https://cаrro.exemplo/parear/ABCD1234", "https:///parear/ABCD1234"] {
            XCTAssertThrowsError(try ConviteDeLigacao(qr: qr), qr) { XCTAssertEqual($0 as? ConviteDeLigacao.Invalido, .outroQR, qr) }
        }
    }

    func testCodigoDigitado() throws {
        for codigo in ["012345", "012 345", " 012-345\n", "Código: 012345"] {
            let c = try ConviteDeLigacao(servidor: " Carro.Exemplo ", codigo: codigo)
            XCTAssertEqual(c.url?.absoluteString, "https://carro.exemplo/parear/012345", codigo)
        }
        XCTAssertEqual(["", "12", "1a2b", "1234567", "٣٤٥", "12 34 56"].map(ConviteDeLigacao.digitos), ["", "12", "12", "123456", "", "123456"])
        for codigo in ["", "12345", "ABCD1234"] {
            XCTAssertThrowsError(try ConviteDeLigacao(servidor: "carro.exemplo", codigo: codigo), codigo) { XCTAssertEqual($0 as? ConviteDeLigacao.Invalido, .codigo) }
        }
        for servidor in ["", "carro", "http://carro.exemplo", "carro.exemplo/token", "u@carro.exemplo", "carro..exemplo", "carro exemplo.com", "carro.exemplo?a", "$(SERVIDOR_DO_PAINEL)"] {
            XCTAssertThrowsError(try ConviteDeLigacao(servidor: servidor, codigo: "012345"), servidor) { XCTAssertEqual($0 as? ConviteDeLigacao.Invalido, .servidor) }
        }
    }

    func testCodigoNuncaApareceEmTexto() throws {
        let c = try ConviteDeLigacao(qr: "https://carro.exemplo/parear/ABCD1234")
        var despejo = ""
        dump(c, to: &despejo)
        for texto in ["\(c)", String(reflecting: c), despejo] { XCTAssertFalse(texto.contains("ABCD1234")) }
    }
}

final class LeituraDoJSONTests: XCTestCase {
    private let agora = Date(timeIntervalSince1970: 2_000_000)
    private func json<T: Decodable>(_ t: T.Type, _ s: String) throws -> T { try JSONDecoder().decode(t, from: Data(s.utf8)) }
    private func comUltima(_ s: String) throws -> EstadoDoCarro {
        var e = EstadoDoCarro()
        e.aplicar(try json(Resposta.Ultima.self, s), recebidaEm: agora)
        return e
    }

    func testIdadeUsaORelogioDoServidor() throws {
        let e = try comUltima(#"{"total":5,"recebido":1000,"agora":1030,"sessao":"s","dados":{"kd":"62.0","kff1006":"-10.5","kff1005":"-20.25"}}"#)
        XCTAssertEqual(e.leituraEm, agora.addingTimeInterval(-30))
        XCTAssertEqual(e.situacao(em: agora), .emMovimento)
        XCTAssertEqual(e.posicao, .init(latitude: -10.5, longitude: -20.25))
        XCTAssertEqual(e.situacao(em: agora.addingTimeInterval(90)), .semLeituraHa(120))
    }

    func testSituacoes() throws {
        XCTAssertEqual(try comUltima(#"{"total":0}"#).situacao(em: agora), .semNenhumaLeitura)
        XCTAssertEqual(try comUltima(#"{"total":1,"recebido":1,"agora":2,"dados":{"kd":"3"}}"#).situacao(em: agora), .ligado)
        XCTAssertEqual(try comUltima(#"{"total":1,"recebido":1,"agora":2,"dados":{}}"#).situacao(em: agora), .ligado)
        let sim = try comUltima(#"{"total":1,"recebido":1,"agora":2,"sessao":"simulacao","dados":{"kd":"80"}}"#)
        XCTAssertEqual(sim.situacao(em: agora), .simulacao)
        XCTAssertNil(sim.leituraEm)
    }

    func testValoresEstranhos() throws {
        let e = try comUltima(#"{"total":1,"recebido":9,"agora":2,"dados":{"kd":"nan","kc":null,"k5":[1],"kff1006":"0","kff1005":"0"}}"#)
        XCTAssertNil(e.velocidade)
        XCTAssertNil(e.posicao)
        XCTAssertEqual(e.leituraEm, agora)
        XCTAssertThrowsError(try comUltima("{}"))
    }

    func testCamposFaltando() throws {
        var e = EstadoDoCarro()
        e.aplicar(try json(Resposta.Consumo.self, #"{"base":10.0,"longo":null,"ref":null,"tanque_pct":null}"#))
        e.aplicar(try json(Resposta.Tanque.self, #"{"pct":null,"fonte":"sensor"}"#))
        e.aplicar(try json(Resposta.Ajustes.self, #"{"combustivel":null}"#))
        XCTAssertNil(e.autonomiaKm); XCTAssertNil(e.kmPorLitro); XCTAssertNil(e.nivelDoTanque)
        XCTAssertEqual(e.textoDeCombustivel, "Sem dado")
        XCTAssertEqual(e.textoDeViagens(em: agora), "Sem dado")
        XCTAssertNil(e.textoDaFaixa)
    }

    func testConsumoETanque() throws {
        var e = EstadoDoCarro()
        e.aplicar(try json(Resposta.Consumo.self, #"{"base":8.4,"longo":8.4,"ref":null,"autonomia":283,"faixa":[241,325]}"#))
        e.aplicar(try json(Resposta.Tanque.self, #"{"pct":82.4,"fonte":"estimado","capacidade":45}"#))
        e.aplicar(try json(Resposta.Ajustes.self, #"{"combustivel":"etanol"}"#))
        XCTAssertEqual(Textos.kmAproximado(e.autonomiaKm!), 280)
        XCTAssertEqual(e.textoDaFaixa, "Entre 240 e 330 km")
        XCTAssertTrue(e.tanqueEstimado)
        XCTAssertFalse(e.autonomiaSemConsumoMedido)
        XCTAssertEqual(e.textoDeCombustivel, "8,4\u{00A0}km\u{2060}/\u{2060}l, Etanol")
        e.aplicar(try json(Resposta.Consumo.self, #"{"base":10,"autonomia":300,"faixa":[1]}"#))
        XCTAssertTrue(e.autonomiaSemConsumoMedido)
        XCTAssertNil(e.kmPorLitro); XCTAssertNil(e.faixaKm)
    }

    func testViagensDeHojeNoFusoDoAparelho() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: -3 * 3600)!
        // 01:00 UTC de 2 de janeiro ainda é 1º de janeiro no fuso -3.
        let t = 1_767_315_600.0
        var e = EstadoDoCarro()
        e.aplicar(try json(Resposta.Viagens.self, #"{"viagens":[{"ini":\#(t),"km":10.4},{"ini":\#(t - 7200),"km":8},{"ini":\#(t - 86400),"km":50}]}"#))
        XCTAssertEqual(e.textoDeViagens(em: Date(timeIntervalSince1970: t), calendario: cal), "2 hoje, 18 km")
        XCTAssertEqual(e.textoDeViagens(em: Date(timeIntervalSince1970: t + 86400), calendario: cal), "Nenhuma hoje")
    }

    func testManutencao() throws {
        func texto(_ s: String) throws -> String {
            var e = EstadoDoCarro()
            e.aplicar(try json(Resposta.Manutencoes.self, s))
            return e.manutencao!.texto
        }
        XCTAssertEqual(try texto(#"{"itens":[]}"#), "Sem dado")
        XCTAssertEqual(try texto(#"{"itens":[{"nome":"A","status":"sem_dado"}]}"#), "Sem dado")
        XCTAssertEqual(try texto(#"{"itens":[{"nome":"A","status":"ok","falta_km":9000},{"nome":"B","status":"ok","falta_km":4000,"falta_dias":60}]}"#), "Em dia. Próxima: B, em 60 dias")
        XCTAssertEqual(try texto(#"{"itens":[{"nome":"A","status":"ok","falta_km":9000},{"nome":"B","status":"vencido","falta_km":-1300},{"nome":"C","status":"logo","falta_dias":3}]}"#), "Vencida: B, passou 1.300 km")
    }

    func testIdades() {
        XCTAssertEqual([10, 60, 3599, 3600, 86399, 86400, 200_000].map { Textos.idade($0) },
                       ["menos de 1 min", "1 min", "59 min", "1 h", "23 h", "1 dia", "2 dias"])
    }

    func testWatchSoRecebeQuatroCampos() throws {
        let r = ResumoParaWatch(autonomiaKm: 283, nivelDoTanque: 0.8, leituraEm: agora, nome: "Azul")
        XCTAssertEqual(Set(r.contexto.keys), ["conectado", "autonomia", "tanque", "leitura", "nome"])
        XCTAssertEqual(ResumoParaWatch(contexto: r.contexto), r)
        XCTAssertNil(ResumoParaWatch(contexto: ResumoParaWatch.contextoDeDesconexao))
        XCTAssertNil(ResumoParaWatch(contexto: [:]))
    }
}

/// Servidor de mentira dentro do processo.
private final class ServidorFalso: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var responder: (URLRequest) -> Result<(Int, String), URLError> = { _ in .success((404, "")) }
    nonisolated(unsafe) static var pedidos: [String] = []
    static let trava = NSLock()

    static var configuracao: URLSessionConfiguration {
        let c = ClienteDoPainel.configuracaoPadrao
        c.protocolClasses = [ServidorFalso.self]
        return c
    }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let r = Self.trava.withLock {
            Self.pedidos.append("\(request.httpMethod ?? "") \(request.url!.path)")
            return Self.responder(request)
        }
        switch r {
        case .failure(let e): client?.urlProtocol(self, didFailWithError: e)
        case .success(let (codigo, corpo)):
            let h = HTTPURLResponse(url: request.url!, statusCode: codigo, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: h, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(corpo.utf8))
            client?.urlProtocolDidFinishLoading(self)
        }
    }
}

private final class CofreFalso: CofreDoEndereco, @unchecked Sendable {
    var salvo: EnderecoDoPainel?
    var quebrado = false
    func ler() throws -> EnderecoDoPainel? { if quebrado { throw ErroDoPainel.cofre }; return salvo }
    func salvar(_ e: EnderecoDoPainel) throws { salvo = e }
    func apagar() throws { salvo = nil }
}

@MainActor
final class ConexaoTests: XCTestCase {
    private let texto = "https://carro.exemplo/abc123"
    private var cofre = CofreFalso()
    private var pendente = CofreFalso()
    private let preferencias = UserDefaults(suiteName: "testes-do-bino")!
    private var arquivo = ArquivoDaUltimaLeitura(url: .temporaryDirectory.appending(path: UUID().uuidString))

    private func modelo(servidor: String? = nil) -> ModeloDoInicio {
        ModeloDoInicio(cofre: cofre, cofrePendente: pendente, preferencias: preferencias, arquivo: arquivo, configuracao: ServidorFalso.configuracao, servidorDeFabrica: servidor)
    }

    private func responderTudo() {
        ServidorFalso.responder = { r in
            let t = Date.now.timeIntervalSince1970
            let corpo = switch r.url!.lastPathComponent {
            case "ultima": #"{"total":1,"recebido":\#(t - 600),"agora":\#(t),"sessao":"s","dados":{"kff1006":"-10.5","kff1005":"-20.25"}}"#
            case "tanque": #"{"pct":50,"fonte":"sensor"}"#
            case "consumo": #"{"base":9,"longo":9,"autonomia":175,"faixa":[150,200]}"#
            case "ajustes": #"{"combustivel":"gasolina"}"#
            case "viagens": #"{"viagens":[]}"#
            default: #"{"itens":[]}"#
            }
            return .success((200, corpo))
        }
    }

    override func setUp() async throws {
        ServidorFalso.pedidos = []
        preferencias.removePersistentDomain(forName: "testes-do-bino")
    }
    override func tearDown() async throws { arquivo.apagar() }

    func testLigaSoComRespostaValida() async throws {
        let m = modelo()
        let casos: [(Result<(Int, String), URLError>, ErroDoPainel)] = [
            (.success((404, "não encontrado")), .recusado), (.success((200, "<html>")), .respostaInvalida),
            (.success((200, "{}")), .respostaInvalida), (.success((302, "")), .respostaInvalida), (.success((502, "")), .foraDoAr),
            (.failure(URLError(.notConnectedToInternet)), .semInternet), (.failure(URLError(.timedOut)), .foraDoAr),
            (.failure(URLError(.cannotConnectToHost)), .foraDoAr), (.failure(URLError(.serverCertificateUntrusted)), .conexaoInsegura),
        ]
        for (resposta, esperado) in casos {
            ServidorFalso.responder = { _ in resposta }
            do { try await m.ligar(texto: texto); XCTFail("deveria falhar") } catch { XCTAssertEqual(error as? ErroDoPainel, esperado) }
            XCTAssertNil(cofre.salvo)
            XCTAssertEqual(m.modo, .exemplo)
        }
        XCTAssertEqual(Set(ServidorFalso.pedidos), ["GET /abc123/ultima"])
    }

    func testFalhaMantemLeituraRealENuncaExemplo() async throws {
        responderTudo()
        let m = modelo()
        try await m.ligar(texto: texto)
        XCTAssertEqual(m.modo, .ligado)
        XCTAssertEqual(m.estado?.autonomiaKm, 175)
        XCTAssertTrue(Set(ServidorFalso.pedidos).isSubset(of: Set(RotaDoPainel.allCases.map { "GET /abc123/" + $0.rawValue })))

        ServidorFalso.responder = { _ in .failure(URLError(.timedOut)) }
        await m.atualizar()
        XCTAssertEqual(m.erro, .foraDoAr)
        XCTAssertEqual(m.estado?.autonomiaKm, 175)

        // App reaberto com o servidor fora do ar: volta a leitura guardada, sem localização.
        let reaberto = modelo()
        await reaberto.atualizar()
        XCTAssertEqual(reaberto.erro, .foraDoAr)
        XCTAssertEqual(reaberto.estado?.autonomiaKm, 175)
        XCTAssertNil(reaberto.estado?.posicao)
        let guardado = try String(contentsOf: arquivo.url, encoding: .utf8)
        for segredo in ["abc123", "carro.exemplo", "10.5", "20.25"] { XCTAssertFalse(guardado.contains(segredo)) }

        arquivo.apagar()
        let semNada = modelo()
        await semNada.atualizar()
        XCTAssertNil(semNada.estado)
    }

    func testParteQueFalhaMantemOValorAnterior() async throws {
        responderTudo()
        let m = modelo()
        try await m.ligar(texto: texto)
        let bom = ServidorFalso.responder
        ServidorFalso.responder = { $0.url!.lastPathComponent == "consumo" ? .success((500, "")) : bom($0) }
        await m.atualizar(completo: true)
        XCTAssertNil(m.erro)
        XCTAssertEqual(m.estado?.incompleto, true)
        XCTAssertEqual(m.estado?.autonomiaKm, 175)
    }

    func testDesligarApagaTudo() async throws {
        responderTudo()
        let m = modelo()
        try await m.ligar(texto: texto)
        try await m.desligar()
        XCTAssertNil(cofre.salvo)
        XCTAssertNil(arquivo.ler())
        XCTAssertEqual(m.modo, .exemplo)
    }

    // MARK: Ligação por código

    private let convite = try! ConviteDeLigacao(qr: "https://novo.exemplo/parear/ABCD1234")
    private let post = "POST /parear/ABCD1234"

    /// Responde o POST com `troca`; o resto segue como estava.
    private func responderTroca(_ troca: Result<(Int, String), URLError>) {
        let resto = ServidorFalso.responder
        ServidorFalso.responder = { $0.httpMethod == "POST" ? troca : resto($0) }
    }

    func testCodigoDoQRLiga() async throws {
        responderTudo()
        nonisolated(unsafe) var pedido: URLRequest?
        let resto = ServidorFalso.responder
        ServidorFalso.responder = { r in
            guard r.httpMethod == "POST" else { return resto(r) }
            pedido = r
            return .success((200, #"{"token":"token-novo_1"}"#))
        }
        let m = modelo()
        try await m.ligar(convite: convite)
        XCTAssertEqual(cofre.salvo?.segredo, "https://novo.exemplo/token-novo_1")
        XCTAssertNil(pendente.salvo)
        XCTAssertFalse(m.temPendente)
        XCTAssertEqual(m.modo, .ligado)
        XCTAssertEqual(pedido?.value(forHTTPHeaderField: "Content-Type"), "application/json")
        let corpo = try XCTUnwrap(pedido?.httpBodyStream)
        corpo.open()
        var bytes = [UInt8](repeating: 0, count: 200)
        let n = corpo.read(&bytes, maxLength: 200)
        XCTAssertEqual(String(decoding: bytes.prefix(n), as: UTF8.self), #"{"nome":"iPhone"}"#)
        XCTAssertEqual(ServidorFalso.pedidos.first, post)
        XCTAssertEqual(ServidorFalso.pedidos.filter { $0.hasPrefix("POST") }.count, 1)
        XCTAssertTrue(Set(ServidorFalso.pedidos.dropFirst()).isSubset(of: Set(RotaDoPainel.allCases.map { "GET /token-novo_1/" + $0.rawValue })))
    }

    func testCodigoDigitadoUsaOServidorDeFabrica() async throws {
        responderTudo()
        responderTroca(.success((200, #"{"token":"token-novo_1"}"#)))
        let m = modelo(servidor: "Fabrica.Exemplo")
        XCTAssertEqual(m.servidorDeFabrica, "fabrica.exemplo")
        try await m.ligar(codigo: "012345")
        XCTAssertEqual(ServidorFalso.pedidos.first, "POST /parear/012345")
        XCTAssertEqual(cofre.salvo?.segredo, "https://fabrica.exemplo/token-novo_1")
    }

    func testSemServidorDeFabricaSoOQRConecta() async throws {
        for configurado in [nil, "", "$(SERVIDOR_DO_PAINEL)", "https://carro.exemplo/token"] {
            let m = modelo(servidor: configurado)
            XCTAssertNil(m.servidorDeFabrica)
            do { try await m.ligar(codigo: "012345"); XCTFail("deveria falhar") } catch {
                XCTAssertEqual(error as? ConviteDeLigacao.Invalido, .servidor)
            }
        }
        XCTAssertEqual(ServidorFalso.pedidos, [])
    }

    func testNomeDoCarro() async throws {
        responderTudo()
        let m = modelo()
        try await m.ligar(texto: texto)
        XCTAssertNil(m.nomeDoCarro)
        m.darNome("  Azul \n")
        XCTAssertEqual(modelo().nomeDoCarro, "Azul")
        m.darNome(String(repeating: "a", count: 50))
        XCTAssertEqual(m.nomeDoCarro?.count, 30)
        m.darNome("  ")
        XCTAssertNil(modelo().nomeDoCarro)
        m.darNome("Azul")
        try await m.desligar()
        XCTAssertNil(m.nomeDoCarro)
        XCTAssertNil(modelo().nomeDoCarro)
        XCTAssertFalse(ServidorFalso.pedidos.contains { !$0.hasPrefix("GET") })
    }

    func testTrocaRecusadaNaoMudaNada() async throws {
        let antigo = try EnderecoDoPainel(texto: texto)
        cofre.salvo = antigo
        let m = modelo()
        let casos: [(Result<(Int, String), URLError>, any Error)] = [
            (.success((404, "")), ErroDaLigacao.codigoRecusado), (.success((429, "")), ErroDaLigacao.muitasTentativas),
            (.success((500, "")), ErroDaLigacao.semResposta(.foraDoAr)), (.success((302, "")), ErroDoPainel.respostaInvalida),
            (.success((200, "<html>")), ErroDoPainel.respostaInvalida), (.success((200, "{}")), ErroDoPainel.respostaInvalida),
            (.success((200, #"{"token":""}"#)), ErroDoPainel.respostaInvalida),
            (.success((200, #"{"token":"../torque/abc"}"#)), ErroDoPainel.respostaInvalida),
            (.failure(URLError(.notConnectedToInternet)), ErroDaLigacao.semResposta(.semInternet)),
        ]
        for (resposta, esperado) in casos {
            ServidorFalso.pedidos = []
            ServidorFalso.responder = { _ in resposta }
            do { try await m.ligar(convite: convite); XCTFail("deveria falhar") } catch {
                XCTAssertEqual(String(reflecting: error), String(reflecting: esperado))
            }
            XCTAssertEqual(ServidorFalso.pedidos, [post])
            XCTAssertEqual(cofre.salvo, antigo)
            XCTAssertNil(pendente.salvo)
            XCTAssertFalse(m.ligando)
        }
    }

    func testLeituraDuplaFazUmPOSTSo() async throws {
        responderTudo()
        responderTroca(.success((200, #"{"token":"token-novo_1"}"#)))
        let m = modelo(), convite = convite
        let leituras = (1...2).map { _ in Task { try await m.ligar(convite: convite) } }
        for leitura in leituras { _ = await leitura.result }
        XCTAssertEqual(ServidorFalso.pedidos.filter { $0.hasPrefix("POST") }, [post])
        XCTAssertEqual(m.modo, .ligado)
    }

    func testFecharATelaNaoPerdeOToken() async throws {
        responderTudo()
        responderTroca(.success((200, #"{"token":"token-novo_1"}"#)))
        let m = modelo(), convite = convite
        let tela = Task { try await m.ligar(convite: convite) }
        await Task.yield()
        tela.cancel()
        try await tela.value
        XCTAssertEqual(cofre.salvo?.segredo, "https://novo.exemplo/token-novo_1")
    }

    func testTrocaDeEnderecoSoDepoisDoTeste() async throws {
        responderTudo()
        let m = modelo()
        try await m.ligar(texto: texto)
        let antigo = cofre.salvo
        ServidorFalso.responder = { $0.httpMethod == "POST" ? .success((200, #"{"token":"token-novo_1"}"#)) : .failure(URLError(.timedOut)) }
        do { try await m.ligar(convite: convite); XCTFail("deveria falhar") } catch {
            XCTAssertEqual(error as? ErroDaLigacao, .guardadoSemTeste(.foraDoAr))
        }
        XCTAssertEqual(cofre.salvo, antigo)
        XCTAssertEqual(m.estado?.autonomiaKm, 175)
        XCTAssertEqual(pendente.salvo?.segredo, "https://novo.exemplo/token-novo_1")

        // Reaberto, ainda oferece o teste e não repete o POST.
        let reaberto = modelo()
        XCTAssertTrue(reaberto.temPendente)
        ServidorFalso.pedidos = []
        responderTudo()
        try await reaberto.testarPendente()
        XCTAssertEqual(cofre.salvo?.segredo, "https://novo.exemplo/token-novo_1")
        XCTAssertNil(pendente.salvo)
        XCTAssertFalse(reaberto.temPendente)
        XCTAssertFalse(ServidorFalso.pedidos.contains { $0.hasPrefix("POST") })
    }

    func testTokenRecusadoNoTesteEDescartado() async throws {
        ServidorFalso.responder = { $0.httpMethod == "POST" ? .success((200, #"{"token":"token-novo_1"}"#)) : .success((404, "")) }
        let m = modelo()
        do { try await m.ligar(convite: convite); XCTFail("deveria falhar") } catch { XCTAssertEqual(error as? ErroDoPainel, .recusado) }
        XCTAssertNil(cofre.salvo)
        XCTAssertNil(pendente.salvo)
        XCTAssertEqual(m.modo, .exemplo)
    }

    func testPrimeiraLigacaoSemRedeFicaComOToken() async throws {
        ServidorFalso.responder = { $0.httpMethod == "POST" ? .success((200, #"{"token":"token-novo_1"}"#)) : .failure(URLError(.timedOut)) }
        let m = modelo()
        do { try await m.ligar(convite: convite); XCTFail("deveria falhar") } catch {
            XCTAssertEqual(error as? ErroDaLigacao, .guardadoSemTeste(.foraDoAr))
        }
        XCTAssertEqual(cofre.salvo?.segredo, "https://novo.exemplo/token-novo_1")
        XCTAssertEqual(m.modo, .ligado)
        XCTAssertEqual(m.erro, .foraDoAr)
        XCTAssertNil(m.estado)
    }

    func testCofreFechadoNaoMostraExemplo() async {
        cofre.quebrado = true
        let m = modelo()
        await m.atualizar()
        XCTAssertEqual(m.modo, .cofreFechado)
        XCTAssertNil(m.estado)
    }

    func testKeychainDeVerdade() throws {
        let k = CofreNoKeychain(servico: "com.furigonetotecnologia.bino.testes")
        try k.apagar()
        XCTAssertNil(try k.ler())
        let a = try EnderecoDoPainel(texto: texto), b = try EnderecoDoPainel(texto: texto + "4")
        try k.salvar(a)
        try k.salvar(b)
        XCTAssertEqual(try k.ler(), b)
        try k.apagar()
        XCTAssertNil(try k.ler())
    }
}

@MainActor
final class CarroTests: XCTestCase {
    /// Desenha a cena e devolve a parte da imagem coberta pelo carro, de 0 a 1.
    private func ocupado(_ desenho: DesenhoDoCarro) throws -> CGRect {
        let largura = 200, altura = 100
        let renderizador = SCNRenderer(device: nil)
        renderizador.scene = desenho.cena
        renderizador.pointOfView = desenho.camera
        let imagem = try XCTUnwrap(renderizador.snapshot(atTime: 0, with: CGSize(width: largura, height: altura), antialiasingMode: .none).cgImage)
        var pixels = [UInt8](repeating: 0, count: largura * altura * 4)
        let contexto = try XCTUnwrap(CGContext(data: &pixels, width: largura, height: altura, bitsPerComponent: 8, bytesPerRow: largura * 4,
                                               space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        contexto.draw(imagem, in: CGRect(x: 0, y: 0, width: largura, height: altura))
        let fundo = Array(pixels[0..<4])
        var area = CGRect.null
        for y in 0..<altura {
            for x in 0..<largura where Array(pixels[(y * largura + x) * 4..<(y * largura + x) * 4 + 4]) != fundo {
                area = area.union(CGRect(x: x, y: y, width: 1, height: 1))
            }
        }
        return area
    }

    func testOCarroApareceECabeEmQualquerAngulo() throws {
        let desenho = DesenhoDoCarro()
        XCTAssertEqual(desenho.carro.eulerAngles.y, -32 * .pi / 180, accuracy: 0.001)
        for angulo in stride(from: -180.0, to: 180, by: 30) {
            desenho.angulo = angulo
            let area = try ocupado(desenho)
            XCTAssertGreaterThan(area.width, 50, "\(angulo)")
            XCTAssertGreaterThan(area.height, 40, "\(angulo)")
            XCTAssertTrue(CGRect(x: 2, y: 2, width: 196, height: 96).contains(area), "\(angulo): \(area)")
        }
    }

    func testPontoSoComLeituraDoTanque() {
        let desenho = DesenhoDoCarro()
        XCTAssertNil(desenho.tanque)
        desenho.marcarTanque(.green)
        let ponto = desenho.tanque
        XCTAssertNotNil(ponto)
        desenho.marcarTanque(.green)
        XCTAssertTrue(ponto === desenho.tanque, "a mesma cor não redesenha")
        desenho.marcarTanque(nil)
        XCTAssertNil(desenho.tanque)

        var e = EstadoDoCarro()
        XCTAssertEqual(e.descricaoDoCarro, "Desenho do carro")
        e.nivelDoTanque = 0.62
        XCTAssertEqual(e.descricaoDoCarro, "Desenho do carro, tanque em 62 por cento")
    }
}

@MainActor
final class AbastecimentoTests: XCTestCase {
    private let endereco = try! EnderecoDoPainel(texto: "https://carro.exemplo/abc123")
    private var leitura = ArquivoDaUltimaLeitura(url: .temporaryDirectory.appending(path: UUID().uuidString + ".json"))
    private var arquivo: ArquivoDosGuardados { .init(ao: leitura, de: endereco) }
    private let pedido = PedidoDeAbastecimento(completa: "a1", t: 1_790_000_000, litros: 30.5, preco_litro: 4.19, combustivel: "etanol", cheio: false, posto: "Posto Exemplo")
    private let lista = #"{"pode_registrar":true,"itens":[{"id":"a1","t":1790000000,"fonte":"detectado","litros":28.7,"preco_litro":null,"total":null,"combustivel":null,"cheio":null,"posto":null,"antes":18.0,"pct":85.0},{"id":"a0","t":1789000000,"fonte":"manual","litros":30.5,"preco_litro":4.19,"total":127.8,"combustivel":"etanol","cheio":false,"posto":"Posto Exemplo","novo":1}],"meses":[{"mes":"2026-12","gasto":412.0,"litros":98.0,"km":760.0,"custo_km":null,"kml":7.8,"incompleto":true}]}"#

    private func modelo() -> ModeloDeAbastecimentos { .init(endereco: endereco, configuracao: ServidorFalso.configuracao, arquivo: arquivo) }

    private func responder(_ post: Result<(Int, String), URLError>, lista outra: (Int, String)? = nil) {
        let get = outra ?? (200, lista)
        ServidorFalso.responder = { $0.httpMethod == "POST" ? post : .success(get) }
    }
    private var posts: Int { ServidorFalso.pedidos.filter { $0 == "POST /abc123/v3/abastecimentos" }.count }

    override func setUp() async throws { ServidorFalso.pedidos = [] }
    override func tearDown() async throws { arquivo.apagar() }

    func testNumeroBrasileiro() {
        let casos: [(String, String?)] = [("30,5", "30.5"), ("30.5", "30.5"), (" 4,199 ", "4.199"), ("30,", "30"), ("40", "40"), ("0,5", "0.5"),
                                          ("", nil), (",5", nil), ("1.234,5", nil), ("1,2,3", nil), ("-3", nil), ("3a", nil), ("1e3", nil), ("٣", nil)]
        for (texto, esperado) in casos {
            XCTAssertEqual(RascunhoDeAbastecimento.numero(texto), esperado.flatMap { Decimal(string: $0) }, texto)
        }
    }

    func testTotais() throws {
        // 30,5 x 4,19 = 127,795: o centavo não se perde.
        XCTAssertEqual(RascunhoDeAbastecimento(litros: "30,5", preco: "4,19").total, Decimal(string: "127.8"))
        XCTAssertEqual(pedido.total, Decimal(string: "127.8"))
        XCTAssertEqual(RascunhoDeAbastecimento(litros: "33,333", preco: "3,999").total, Decimal(string: "133.3"))
        XCTAssertNil(RascunhoDeAbastecimento(litros: "0", preco: "4").total)
        XCTAssertNil(RascunhoDeAbastecimento(litros: "30", preco: "").total)
        XCTAssertEqual(Textos.reais(Decimal(string: "1127.8")!).replacingOccurrences(of: "\u{00A0}", with: " "), "R$ 1.127,80")
        XCTAssertEqual(Textos.mes("2026-03"), "Março de 2026")
        XCTAssertEqual(Textos.mes("x"), "x")
    }

    func testLimitesDoFormulario() throws {
        typealias P = RascunhoDeAbastecimento.Problema
        let casos: [(String, String, EstadoDoCarro.Combustivel?, P)] = [
            ("0", "4", .etanol, .litros), ("150,1", "4", .etanol, .litros), ("x", "4", .etanol, .litros),
            ("30", "0,49", .etanol, .preco), ("30", "20,01", .etanol, .preco), ("30", "", .etanol, .preco), ("30", "4", nil, .combustivel),
        ]
        for (l, p, c, esperado) in casos {
            XCTAssertThrowsError(try RascunhoDeAbastecimento(litros: l, preco: p, combustivel: c).pedido(), "\(l) \(p)") { XCTAssertEqual($0 as? P, esperado) }
        }
        let certo = try RascunhoDeAbastecimento(litros: "150", preco: "0,5", combustivel: .gasolina, posto: "  " + String(repeating: "a", count: 80)).pedido()
        XCTAssertEqual(certo.posto?.count, 60)
        XCTAssertEqual(certo.combustivel, "gasolina")
        XCTAssertNil(try RascunhoDeAbastecimento(litros: "1", preco: "1", combustivel: .etanol, posto: "  ").pedido().posto)
    }

    func testListaDoContrato() async throws {
        responder(.success((500, "")))
        let m = modelo()
        await m.atualizar()
        XCTAssertNil(m.erro)
        XCTAssertEqual(m.faltaInformar.map(\.id), ["a1"])
        XCTAssertEqual(m.informados.map(\.id), ["a0"])
        XCTAssertNil(m.dados?.meses.first?.custo_km)
        XCTAssertEqual(ServidorFalso.pedidos, ["GET /abc123/v3/abastecimentos"])
        let r = RascunhoDeAbastecimento(completando: m.faltaInformar[0], combustivel: .etanol)
        XCTAssertEqual([r.litros, r.preco, r.completa], ["28,7", "", "a1"])
        XCTAssertEqual(r.quando, Date(timeIntervalSince1970: 1_790_000_000))
        let dezembro = Date(timeIntervalSince1970: 1_796_500_000)
        XCTAssertEqual(m.dados?.mes(de: dezembro)?.gasto, 412)
        XCTAssertNil(m.dados?.mes(de: dezembro.addingTimeInterval(-60 * 86400)))
    }

    func testEnviaSoOCombinado() async throws {
        var corpo: [String: Any] = [:]
        ServidorFalso.responder = { [lista] r in
            guard r.httpMethod == "POST", let s = r.httpBodyStream else { return .success((200, lista)) }
            s.open()
            var b = [UInt8](repeating: 0, count: 2000)
            let n = s.read(&b, maxLength: 2000)
            corpo = (try? JSONSerialization.jsonObject(with: Data(b.prefix(n)))) as? [String: Any] ?? [:]
            return .success((200, #"{"id":"a1"}"#))
        }
        let m = modelo()
        let r = try await m.registrar(pedido)
        XCTAssertEqual(r, .enviado)
        XCTAssertEqual(m.fila, [])
        XCTAssertEqual(Set(corpo.keys), ["pedido", "completa", "t", "litros", "preco_litro", "combustivel", "cheio", "posto"])
        XCTAssertEqual(corpo["pedido"] as? String, pedido.pedido)
        XCTAssertEqual(corpo["preco_litro"] as? Double, 4.19)
        XCTAssertEqual(ServidorFalso.pedidos.first, "POST /abc123/v3/abastecimentos")
        await m.atualizar()
        XCTAssertEqual(posts, 1)
    }

    func testSemRedeGuardaEReenviaComOMesmoPedido() async throws {
        responder(.failure(URLError(.notConnectedToInternet)))
        let r = try await modelo().registrar(pedido)
        XCTAssertEqual(r, .guardado)

        // App reaberto: a fila volta do arquivo, e o detectado respondido não aparece mais como pendência.
        let m = modelo()
        XCTAssertEqual(m.fila.map(\.pedido), [pedido])
        await m.atualizar()
        XCTAssertEqual(m.fila.map(\.pedido), [pedido])
        XCTAssertEqual(m.faltaInformar, [])

        var repetidos: [String] = []
        let resposta = lista
        ServidorFalso.responder = { r in
            guard r.httpMethod == "POST", let s = r.httpBodyStream else { return .success((200, resposta)) }
            s.open()
            var b = [UInt8](repeating: 0, count: 2000)
            let n = s.read(&b, maxLength: 2000)
            repetidos.append((try? JSONDecoder().decode(PedidoDeAbastecimento.self, from: Data(b.prefix(n))))?.pedido ?? "")
            return .success((200, #"{"id":"a1"}"#))
        }
        await m.enviarOQueFalta()
        XCTAssertEqual(repetidos, [pedido.pedido])
        XCTAssertEqual(m.fila, [])
        await m.enviarOQueFalta()
        XCTAssertEqual(repetidos.count, 1)
        XCTAssertEqual(modelo().fila, [])
    }

    func testRespostaEstranhaNaoContaComoEnviado() async throws {
        for resposta in [(200, "<html>"), (200, "{}"), (302, ""), (500, "")] {
            responder(.success(resposta))
            let m = modelo()
            let r = try await m.registrar(pedido)
            XCTAssertEqual(r, .guardado, "\(resposta)")
            m.apagarGuardado(pedido.id)
        }
    }

    func testRecusaNaTelaDevolveOFormulario() async throws {
        let casos: [(Int, String, ErroDoRegistro)] = [
            (400, #"{"erro":"litros fora do limite"}"#, .dados("litros fora do limite")), (400, "x", .dados(nil)), (400, #"{"erro":" "}"#, .dados(nil)), (403, "{}", .semPermissao),
        ]
        for (codigo, corpo, esperado) in casos {
            responder(.success((codigo, corpo)))
            let m = modelo()
            do { _ = try await m.registrar(pedido); XCTFail("aceitou \(codigo)") } catch { XCTAssertEqual(error, .registro(esperado)) }
            XCTAssertEqual(m.fila, [])
            XCTAssertEqual(modelo().fila, [])
        }
    }

    func testRecusaNoReenvioFicaGuardadaESemInsistir() async throws {
        responder(.failure(URLError(.timedOut)))
        let m = modelo()
        _ = try await m.registrar(pedido)
        responder(.success((403, "{}")))
        await m.enviarOQueFalta()
        XCTAssertEqual(m.fila.first?.recusa, .semPermissao)
        let antes = posts
        await m.enviarOQueFalta()
        XCTAssertEqual(posts, antes)
        responder(.success((400, #"{"erro":"antigo demais"}"#)))
        await m.tentarDeNovo(pedido.id)
        XCTAssertEqual(modelo().fila.first?.recusa, .dados("antigo demais"))
        XCTAssertEqual(RascunhoDeAbastecimento(corrigindo: pedido).litros, "30,5")
    }

    func testAcessoInvalidoNaoPerdeOAbastecimento() async throws {
        responder(.success((404, "")), lista: (404, ""))
        let m = modelo()
        let r = try await m.registrar(pedido)
        XCTAssertEqual(r, .guardado)
        await m.atualizar()
        XCTAssertTrue(m.semRota)
        XCTAssertFalse(m.podeRegistrar)
        XCTAssertEqual(m.fila.map(\.recusa), [nil])
        XCTAssertEqual(posts, 1, "sem a rota, não insiste")
    }

    func testMuitosRegistrosEsperaSemInsistir() async throws {
        responder(.success((429, "")))
        let m = modelo()
        var outro = pedido
        outro.pedido = "outro"
        for p in [pedido, outro] {
            let r = try await m.registrar(p)
            XCTAssertEqual(r, .guardado)
        }
        await m.enviarOQueFalta()
        await m.atualizar()
        XCTAssertEqual(posts, 1)
        XCTAssertEqual(m.fila.map(\.recusa), [nil, nil])
        XCTAssertTrue(m.esperando())
        XCTAssertFalse(m.esperando(em: .now.addingTimeInterval(16 * 60)))
    }

    func testPermissaoVemDesligada() async throws {
        for pode in ["false", "null"] {
            responder(.success((403, "")), lista: (200, #"{"pode_registrar":\#(pode),"itens":[],"meses":[]}"#))
            let m = modelo()
            XCTAssertTrue(m.podeRegistrar, "sem lista, guarda")
            await m.atualizar()
            XCTAssertTrue(m.semPermissao)
            XCTAssertFalse(m.podeRegistrar)
        }
    }

    func testFilaSeparadaPorServidor() async throws {
        responder(.failure(URLError(.timedOut)))
        _ = try await modelo().registrar(pedido)
        let outro = ArquivoDosGuardados(ao: leitura, de: try EnderecoDoPainel(texto: "https://outro.exemplo/abc123"))
        XCTAssertEqual(outro.ler(), [])
        let novoAcesso = ArquivoDosGuardados(ao: leitura, de: try EnderecoDoPainel(texto: "https://carro.exemplo/outro-token"))
        XCTAssertEqual(novoAcesso.ler()?.count, 1)
        XCTAssertFalse(arquivo.url.absoluteString.contains("carro.exemplo") || arquivo.url.absoluteString.contains("abc123"))
        try Data("estragado".utf8).write(to: arquivo.url)
        do { _ = try await modelo().registrar(pedido); XCTFail("gravou por cima") } catch { XCTAssertEqual(error, .naoGuardou) }
    }

    func testExemploNaoRegistra() {
        let m = ModeloDeAbastecimentos(exemplo: .exemplo())
        XCTAssertFalse(m.podeRegistrar)
        XCTAssertNotNil(m.dados?.mes(de: .now))
    }
}
