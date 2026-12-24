import Network
import XCTest
@testable import Bino

/// Um servidor IMAP de mentira, só dentro do teste, com dados inventados.
private final class IMAPFalso: @unchecked Sendable {
    private let ouvinte = try! NWListener(using: .tcp, on: .any)
    private let fila = DispatchQueue(label: "imap-falso")
    private var comandos: [String] = []
    private var vivas: [NWConnection] = []
    private let responder: @Sendable (String) -> String

    init(_ responder: @escaping @Sendable (String) -> String) { self.responder = responder }

    var recebidos: [String] { fila.sync { comandos } }

    func ligar() async -> UInt16 {
        ouvinte.newConnectionHandler = { [self] c in
            vivas.append(c)
            c.start(queue: fila)
            c.send(content: Data("* OK pronto\r\n".utf8), completion: .idempotent)
            ler(c, Data())
        }
        await withCheckedContinuation { (k: CheckedContinuation<Void, Never>) in
            ouvinte.stateUpdateHandler = { if case .ready = $0 { k.resume() } }
            ouvinte.start(queue: fila)
        }
        return ouvinte.port!.rawValue
    }

    func desligar() { ouvinte.cancel(); fila.sync { vivas.forEach { $0.cancel() } } }

    private func ler(_ c: NWConnection, _ antes: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 9999) { [self] d, _, _, _ in
            guard let d else { return }
            var tudo = antes + d
            let t = String(decoding: tudo, as: UTF8.self)
            if t.range(of: #"\{\d+\}\r\n$"#, options: .regularExpression) != nil {
                c.send(content: Data("+ pode\r\n".utf8), completion: .idempotent)
            } else if t.hasSuffix("\r\n") {
                let linha = t.trimmingCharacters(in: .newlines), marca = linha.prefix { $0 != " " }
                let comando = String(linha.dropFirst(marca.count + 1))
                comandos.append(comando)
                let r = responder(comando)
                // Aos pedaços, como na rede.
                let bytes = Data((r.hasPrefix("NO") ? "\(marca) \(r)\r\n" : "\(r)\(marca) OK feito\r\n").utf8), meio = bytes.count / 2
                c.send(content: bytes.prefix(meio), completion: .idempotent)
                c.send(content: bytes.dropFirst(meio), completion: .idempotent)
                tudo = Data()
            }
            ler(c, tudo)
        }
    }
}

private final class CofreFalso: CofreDoEmail, @unchecked Sendable {
    var conta: ContaDeEmail?
    func ler() -> ContaDeEmail? { conta }
    func salvar(_ c: ContaDeEmail) throws { conta = c }
    func apagar() { conta = nil }
}

@MainActor
final class EmailTests: XCTestCase {
    private let agora = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 10))!
    private let cofre = CofreFalso()
    private var servidor: IMAPFalso!

    nonisolated private static func literal(_ t: String) -> String { "{\(t.utf8.count)}\r\n\(t)" }

    nonisolated private static func cabecalho(_ uid: Int, _ de: String, _ assunto: String, _ flags: String = "") -> String {
        #"* \#(uid) FETCH (UID \#(uid) FLAGS (\#(flags)) INTERNALDATE " 4-Dec-2026 12:30:00 +0000" BODY[HEADER.FIELDS (FROM SUBJECT)] \#(literal("From: \(de)\r\nSubject: \(assunto)\r\n\r\n")))\#r\#n"#
    }

    nonisolated private static let caixa: @Sendable (String) -> String = { c in
        if c.hasPrefix("LOGIN") { return c.contains("senhadeapp") && !c.contains("\"ana\"") ? "" : "NO [AUTHENTICATIONFAILED] segredo do servidor" }
        if c.hasPrefix("EXAMINE") { return "* 30 EXISTS\r\n* OK [UIDVALIDITY 77] ok\r\n" }
        if c.hasPrefix("UID SEARCH") { return "* SEARCH \((1...30).map(String.init).joined(separator: " "))\r\n" }
        if c.contains("BODYSTRUCTURE") {
            return #"* 9 FETCH (UID 9 FLAGS (\Seen) INTERNALDATE "24-Dec-2026 12:30:00 +0000" BODYSTRUCTURE ((("TEXT" "HTML" ("CHARSET" "utf-8") NIL NIL "BASE64" 900 9 NIL NIL NIL)("TEXT" "PLAIN" ("CHARSET" "iso-8859-1") NIL NIL "QUOTED-PRINTABLE" 90 3 NIL NIL NIL) "ALTERNATIVE")("TEXT" "PLAIN" ("NAME" "a.txt") NIL NIL "7BIT" 5 1 NIL ("ATTACHMENT" ("FILENAME" "a (1).txt")) NIL) "MIXED") BODY[HEADER.FIELDS (FROM SUBJECT)] \#(literal("From: Loja <loja@exemplo.org>\r\nSubject: Pedido enviado\r\n\r\n")))\#r\#n"#
        }
        if c.contains("BODY.PEEK[1.2]") { return "* 9 FETCH (UID 9 BODY[1.2]<0> \(literal("Ol=E1! Chega =\r\namanh=E3. Veja em https://loja.exemplo.org/p?chave=abc")))\r\n" }
        if c.hasPrefix("UID FETCH") {
            return cabecalho(29, "=?utf-8?Q?Jo=C3=A3o_?= =?utf-8?B?U2lsdmE=?= <joao@exemplo.org>", "Almoço", "\\Seen") + cabecalho(30, "Banco", "Seu código é 482 913")
        }
        return c == "LOGOUT" ? "* BYE\r\n" : "NO"
    }

    private func ferramenta(_ r: @escaping @Sendable (String) -> String = caixa, conectar: Bool = true) async throws -> FerramentaEmail {
        servidor = IMAPFalso(r)
        let porta = await servidor.ligar(), site = URL(string: "https://exemplo.org")!
        let f = FerramentaEmail(cofre: cofre, provedores: [.init(id: "t", nome: "T", servidor: "127.0.0.1", porta: porta, criarSenha: site, ajuda: site, passos: "", soONome: true)], parametros: { .tcp })
        (f.provedor, f.email, f.senha) = ("t", " Ana@exemplo.org ", "senha deapp")
        if conectar { try await f.conectar() }
        return f
    }

    override func tearDown() async throws { servidor?.desligar() }

    private func usar(_ f: FerramentaEmail, _ nome: String, _ a: String) async throws -> String {
        guard case .texto(let t, _) = try await f.executar(nome, argumentos: Data(a.utf8), agora: agora) else { return "" }
        return t
    }

    func testConectaTentaONomeEDepoisOEnderecoEApagaAoDesligar() async throws {
        let f = try await ferramenta()
        XCTAssertEqual(cofre.conta?.usuario, "ana@exemplo.org")
        XCTAssertEqual(cofre.conta?.senha, "senhadeapp")
        XCTAssertTrue(f.temAcesso && f.senha.isEmpty)
        XCTAssertFalse("\(cofre.conta!)".contains("senhadeapp"))
        f.desligar()
        XCTAssertNil(cofre.conta)
        XCTAssertFalse(f.temAcesso)
    }

    func testSenhaRecusadaNaoGuardaNemRepeteOServidor() async throws {
        let f = try await ferramenta({ $0.hasPrefix("LOGIN") ? "NO segredo do servidor" : "" }, conectar: false)
        do { try await f.conectar(); XCTFail() } catch {
            let m = (error as! FalhaDaFerramenta).mensagem
            XCTAssertTrue(m.contains("senha de app") && !m.contains("segredo"))
        }
        XCTAssertNil(cofre.conta)
    }

    /// Com os parâmetros de verdade, um servidor sem TLS nunca vê a senha.
    func testSemTLSNaoMandaASenha() async throws {
        servidor = IMAPFalso(Self.caixa)
        let porta = await servidor.ligar()
        do {
            try await ClienteIMAP.sessao(servidor: "127.0.0.1", porta: porta, usuario: "a", senha: "senhadeapp", parametros: ClienteIMAP.tls, prazo: .seconds(4)) { _ in }
            XCTFail()
        } catch { XCTAssertEqual(error as? FalhaDoEmail, .semResposta) }
        XCTAssertFalse(servidor.recebidos.joined().contains("senhadeapp"))
    }

    func testListaBuscaELeSemAlterarACaixa() async throws {
        let f = try await ferramenta()
        let lista = try await usar(f, "email_listar", #"{"maximo":50}"#).split(separator: "\n")
        XCTAssertEqual(lista.count, 2)
        XCTAssertTrue(lista[0].hasPrefix("• id 77.30 | não lido | Banco | Seu código é [código oculto] | "), "\(lista[0])")
        XCTAssertTrue(lista[1].hasPrefix("• id 77.29 | João Silva <joao@exemplo.org> | Almoço | "), "\(lista[1])")
        let semID = try await usar(f, "email_listar", #"{"nao_lidos":true,"sem_id":true}"#)
        XCTAssertFalse(semID.contains("77."))
        _ = try await usar(f, "email_buscar", #"{"remetente":"João\r\nB9 DELETE","assunto":"a\"b","desde":"2026-12-20","ate":"2026-12-24"}"#)

        let lido = try await usar(f, "email_ler", #"{"id":"77.9"}"#)
        XCTAssertTrue(lido.hasPrefix("De: Loja <loja@exemplo.org>\nAssunto: Pedido enviado\nData: "), lido)
        XCTAssertTrue(lido.hasSuffix("Olá! Chega amanhã. Veja em [link de loja.exemplo.org]"), lido)
        do { _ = try await usar(f, "email_ler", #"{"id":"76.9"}"#); XCTFail() } catch { XCTAssertTrue("\(error)".contains("mudou")) }

        let c = servidor.recebidos
        XCTAssertTrue(c.contains("UID FETCH 21,22,23,24,25,26,27,28,29,30 (UID FLAGS INTERNALDATE BODY.PEEK[HEADER.FIELDS (FROM SUBJECT)])"))
        XCTAssertTrue(c.contains("UID SEARCH CHARSET UTF-8 FROM {14}\r\nJoãoB9 DELETE SUBJECT \"a\\\"b\" SINCE 20-Dec-2026 BEFORE 25-Dec-2026"), "\(c)")
        for x in c {
            XCTAssertNotNil(x.range(of: "^(LOGIN |EXAMINE INBOX$|UID SEARCH|UID FETCH|LOGOUT$)", options: .regularExpression), x)
            XCTAssertFalse(x.contains("BODY["), x)
        }
    }

    func testServidorCaladoOuMalfeitoVoltaErro() async throws {
        cofre.conta = .init(provedor: "t", email: "a@b.co", usuario: "a", senha: "senhadeapp")
        let fundo = String(repeating: "(", count: 50_000)
        let f = try await ferramenta({ $0.contains("SEARCH") ? "* SEARCH 5\r\n" : $0.contains("FETCH") ? "* 5 FETCH \(fundo)\r\n" : "" }, conectar: false)
        let t = try await usar(f, "email_listar", "{}")
        XCTAssertEqual(t, "Nenhum email encontrado.")
        servidor.desligar()
        do { _ = try await usar(f, "email_listar", "{}"); XCTFail() } catch { XCTAssertTrue("\(error)".contains("não respondeu")) }
    }

    func testOcultaCodigosELinksDeSenha() {
        for (assunto, corpo, segredo) in [
            ("Seu código de verificação", "Use 482913 para entrar.", "482913"),
            ("Olá", "Your code is\n4 8 2\n9 1 3", "9 1 3"),
            ("Verification", "G-482913 is your code", "482913"),
            ("Código", "WDJB-MJHT", "WDJB"),
            ("Acesso", "Seu código é XKPQRT", "XKPQRT"),
            ("Conta", "Senha: girassol", "girassol"),
            ("Redefinir senha", "Clique: https://click.exemplo.org/ls/a8Xk", "a8Xk"),
            ("Redefinir senha", "www.exemplo.org/r/zzkey", "zzkey"),
            ("Magic", "Toque para fazer login: app-x://entrar/zzkey", "zzkey"),
            ("Código", TextoDoEmail.limpar("48\u{200B}29\u{200B}13"), "2913"),
            ("Confirme", "Seu token abcd12ef34 vale 10 minutos", "abcd12ef34"),
            ("Novidades", "https://loja.exemplo.org/p?t=zzkey", "zzkey"),
        ] {
            let r = SegredosDoEmail.ocultar(corpo, contexto: assunto)
            XCTAssertFalse(r.contains(segredo), r)
            XCTAssertTrue(r.contains("[código oculto]") || r.contains("[link de loja.exemplo.org]"), r)
        }
        XCTAssertEqual(SegredosDoEmail.ocultar("Reunião dia 28/12/2026, sala 1204."), "Reunião dia 28/12/2026, sala 1204.")
    }

    func testTextoDeHTML() {
        let t = TextoDoEmail.semHTML(#"<head><style>p{}</style></head><p>Ol&aacute;&#33;</p><img src="https://x.org/a.png"><a href="https://x.org/t">Ver</a><script>x()"#)
        XCTAssertEqual(TextoDoEmail.limpar(t), "Olá!\nVer")
    }

    func testEscreverSoPreparaERecusaEnderecoRuim() async throws {
        let f = FerramentaEmail(cofre: cofre)
        guard case .acao(.email(let e)) = try await f.executar("email_escrever", argumentos: Data(#"{"para":"ana@exemplo.org","assunto":"Oi\r\nBcc: x@y.org","texto":"A & B\nC"}"#.utf8), agora: agora) else { return XCTFail() }
        XCTAssertEqual(e.assunto, "Oi Bcc: x@y.org")
        XCTAssertEqual(e.link?.absoluteString, "mailto:ana@exemplo.org?subject=Oi%20Bcc%3A%20x@y.org&body=A%20%26%20B%0D%0AC")
        XCTAssertNil(EmailPreparado(.init(para: "a@b.org,c@d.org", texto: "")).para)
    }

    func testRegrasSoListamOuPreparam() async throws {
        let funcoes = FerramentaEmail(cofre: cofre).funcoes
        for (frase, nome, trecho) in [
            ("Tenho emails novos?", "email_listar", #""nao_lidos":true"#), ("Quais emails não lidos?", "email_listar", "nao_lidos"),
            ("emails de hoje", "email_buscar", #""desde":"2026-12-24""#), ("Mostra os e-mails do banco", "email_buscar", #""remetente":"banco""#),
            ("Manda um email para ana@exemplo.org", "email_escrever", "ana@exemplo.org"), ("o que tem na caixa de entrada", "email_listar", "sem_id"),
        ] {
            let c = await EscolhaPorRegras().escolher(frase, entre: funcoes, agora: agora)
            XCTAssertEqual(c?.funcao, nome, frase)
            XCTAssertTrue(String(decoding: c?.argumentos ?? Data(), as: UTF8.self).contains(trecho), frase)
        }
    }

    func testSemAceiteAIANaoTemEmail() async throws {
        let p = UserDefaults(suiteName: "email-teste")!
        p.removePersistentDomain(forName: "email-teste")
        let f = try await ferramenta(conectar: false)
        let c = CadastroDeFerramentas([f], preferencias: p)
        f.senha = "senhadeapp"
        let problema = await c.conectar(f)
        XCTAssertNil(problema)
        c.responderAceite(false, para: f)
        XCTAssertTrue(c.funcoesDaIA.isEmpty)
        let r = await c.responderSemIA("Tenho emails novos?", agora: agora)
        XCTAssertTrue(r?.texto.contains("João Silva") == true)
        c.responderAceite(true, para: f)
        XCTAssertEqual(c.funcoesDaIA.count, 4)
        c.desligar(f)
        XCTAssertNil(cofre.conta)
    }
}
