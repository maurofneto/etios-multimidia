import Foundation

/// Fala com um serviço por MCP (Streamable HTTP): lista as funções e chama uma. Mais nada.
/// Usa a versão 2026-07-28, sem sessão, e volta à forma anterior, com `initialize`, quando o serviço ainda não a conhece.
actor ClienteMCP {
    static let versao = "2026-07-28", anteriores = ["2025-11-25", "2025-06-18", "2025-03-26"]
    static let prazo = Duration.seconds(20)
    private static let maximoDeBytes = 2_000_000, maximoDeFuncoes = 200, maximoDeTexto = 8000

    private enum Forma { case atual, anterior(versao: String, sessao: String?) }

    private struct Resposta {
        var codigo: Int
        var sessao: String?
        var corpo: ValorJSON?
        var resultado: ValorJSON? { corpo?["result"] }
        var erro: Int? { if case .inteiro(let n)? = corpo?["error"]?["code"] { n } else { nil } }
    }

    private let segredo: SegredoDoServico
    private let sessao: URLSession
    private var forma: Forma?
    private var numero = 0

    init(_ segredo: SegredoDoServico, configuracao: URLSessionConfiguration) {
        self.segredo = segredo
        let c = configuracao.copy() as! URLSessionConfiguration
        c.timeoutIntervalForRequest = 20
        c.timeoutIntervalForResource = 20
        // Um redirecionamento levaria a chave e os dados para outro lugar.
        sessao = URLSession(configuration: c, delegate: SemRedirecionamento(), delegateQueue: nil)
    }

    /// Abre, usa e encerra, tudo dentro do prazo.
    static func usar<T: Sendable>(
        _ segredo: SegredoDoServico, configuracao: URLSessionConfiguration, prazo: Duration = ClienteMCP.prazo, _ uso: @escaping @Sendable (ClienteMCP) async throws -> T
    ) async throws -> T {
        let cliente = ClienteMCP(segredo, configuracao: configuracao)
        defer { Task { await cliente.encerrar() } }
        return try await withThrowingTaskGroup(of: T.self) { grupo in
            defer { grupo.cancelAll() }
            grupo.addTask { try await uso(cliente) }
            grupo.addTask {
                try await Task.sleep(for: prazo)
                throw FalhaDaFerramenta("O serviço demorou demais para responder.")
            }
            return try await grupo.next()!
        }
    }

    private func encerrar() {
        if case .anterior(_, let s?)? = forma {
            var p = pedido()
            p.httpMethod = "DELETE"
            p.setValue(s, forHTTPHeaderField: "Mcp-Session-Id")
            sessao.dataTask(with: p).resume()
        }
        sessao.finishTasksAndInvalidate()
    }

    /// As funções que o Bino consegue usar, e quantas ficaram de fora.
    func funcoes() async throws -> (funcoes: [FuncaoDoServico], recusadas: Int) {
        var r = try await primeiraLista(), todas: [ValorJSON] = [], vistos: Set<String> = []
        while true {
            guard case .lista(let l)? = r["tools"] else { throw Self.invalida }
            todas += l
            guard let cursor = r["nextCursor"]?.comoTexto, !cursor.isEmpty, todas.count < Self.maximoDeFuncoes, vistos.insert(cursor).inserted else { break }
            r = try await pedir("tools/list", ["cursor": .texto(cursor)])
        }
        var nomes: Set<String> = []
        let boas = todas.prefix(Self.maximoDeFuncoes).compactMap(FuncaoDoServico.init).filter { nomes.insert($0.nome).inserted }
        return (boas, todas.count - boas.count)
    }

    func chamar(_ nome: String, _ argumentos: ValorJSON) async throws -> (texto: String, falhou: Bool) {
        let r = try await pedir("tools/call", ["name": .texto(nome), "arguments": argumentos], nome: nome)
        return (Self.texto(r), r["isError"] == .logico(true))
    }

    private static func texto(_ r: ValorJSON) -> String {
        var partes: [String] = []
        if case .lista(let itens)? = r["content"] {
            for i in itens {
                switch i["type"]?.comoTexto {
                case "text": partes.append(i["text"]?.comoTexto ?? "")
                case "resource": partes.append(i["resource"]?["text"]?.comoTexto ?? "[arquivo que o Bino não abre]")
                case "resource_link": partes.append("[link: \(i["name"]?.comoTexto ?? "") \(i["uri"]?.comoTexto ?? "")]")
                default: partes.append("[imagem, som ou arquivo que o Bino não abre]")
                }
            }
        }
        if partes.allSatisfy(\.isEmpty), let s = r["structuredContent"] { partes = [String(decoding: s.dados, as: UTF8.self)] }
        let t = TextoDoEmail.limpar(partes.joined(separator: "\n"))
        if t.isEmpty { return "O serviço respondeu sem texto." }
        return t.count > maximoDeTexto ? "\(t.prefix(maximoDeTexto - 20))\n[resposta cortada]" : t
    }

    // MARK: Protocolo

    private static let invalida = FalhaDaFerramenta("O serviço respondeu de um jeito que o Bino não entende.")

    /// Listar não altera nada, então é aqui que o app descobre a versão do serviço.
    private func primeiraLista() async throws -> ValorJSON {
        if forma != nil { return try await pedir("tools/list", [:]) }
        forma = .atual
        let r = try await enviar("tools/list", [:])
        if r.codigo == 200, let resultado = r.resultado { return try Self.completo(resultado) }
        switch r.erro {
        case .some(-32022):
            guard case .lista(let l)? = r.corpo?["error"]?["data"]?["supported"], l.contains(where: { Self.anteriores.contains($0.comoTexto ?? "") }) else {
                throw FalhaDaFerramenta("O serviço usa uma versão que o Bino ainda não conhece.")
            }
        case .some(-32020), .some(-32021): throw Self.invalida
        default: break
        }
        forma = .anterior(versao: Self.anteriores[0], sessao: nil)
        let i = try await enviar("initialize", ["protocolVersion": .texto(Self.anteriores[0]), "capabilities": .objeto([:]), "clientInfo": Self.app])
        guard i.codigo == 200, let aceita = i.resultado?["protocolVersion"]?.comoTexto, Self.anteriores.contains(aceita) else {
            throw FalhaDaFerramenta("Esse endereço não respondeu como um serviço MCP. Confira o endereço.")
        }
        forma = .anterior(versao: aceita, sessao: i.sessao)
        _ = try await enviar("notifications/initialized", nil)
        return try await pedir("tools/list", [:])
    }

    private func pedir(_ metodo: String, _ dados: [String: ValorJSON], nome: String? = nil) async throws -> ValorJSON {
        if forma == nil { _ = try await primeiraLista() }
        let r = try await enviar(metodo, dados, nome: nome)
        guard r.codigo == 200, let resultado = r.resultado else {
            throw r.corpo?["error"] == nil ? FalhaDaFerramenta("O serviço está com problema (erro \(r.codigo)).") : FalhaDaFerramenta("O serviço recusou o pedido.")
        }
        return try Self.completo(resultado)
    }

    /// Sem o campo, a resposta está completa: é assim nas versões anteriores.
    private static func completo(_ r: ValorJSON) throws -> ValorJSON {
        switch r["resultType"]?.comoTexto {
        case nil, "complete"?: return r
        case "input_required"?: throw FalhaDaFerramenta("O serviço pediu mais informações no meio do caminho, e o Bino ainda não faz isso.")
        default: throw invalida
        }
    }

    private static let app = ValorJSON.objeto(["name": .texto("Bino"), "version": .texto("1.0")])

    private func pedido() -> URLRequest {
        var p = URLRequest(url: segredo.endereco)
        p.httpMethod = "POST"
        p.setValue("application/json", forHTTPHeaderField: "Content-Type")
        p.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        if let chave = segredo.chave { p.setValue("Bearer \(chave)", forHTTPHeaderField: "Authorization") }
        return p
    }

    /// Sem dados, é um aviso: não tem id nem resposta.
    private func enviar(_ metodo: String, _ dados: [String: ValorJSON]?, nome: String? = nil) async throws -> Resposta {
        numero += 1
        var p = pedido(), corpo: [String: ValorJSON] = ["jsonrpc": .texto("2.0"), "method": .texto(metodo)]
        if var dados {
            corpo["id"] = .inteiro(numero)
            if case .atual? = forma {
                dados["_meta"] = .objeto([
                    "io.modelcontextprotocol/protocolVersion": .texto(Self.versao), "io.modelcontextprotocol/clientInfo": Self.app,
                    "io.modelcontextprotocol/clientCapabilities": .objeto([:]),
                ])
            }
            corpo["params"] = .objeto(dados)
        }
        switch forma {
        case .anterior(let versao, let s)?:
            if metodo != "initialize" { p.setValue(versao, forHTTPHeaderField: "MCP-Protocol-Version") }
            if let s { p.setValue(s, forHTTPHeaderField: "Mcp-Session-Id") }
        default:
            p.setValue(Self.versao, forHTTPHeaderField: "MCP-Protocol-Version")
            p.setValue(metodo, forHTTPHeaderField: "Mcp-Method")
            if let nome { p.setValue(Self.cabecalho(nome), forHTTPHeaderField: "Mcp-Name") }
        }
        p.httpBody = ValorJSON.objeto(corpo).dados

        do {
            let (bytes, r) = try await sessao.bytes(for: p)
            guard let http = r as? HTTPURLResponse else { throw Self.invalida }
            try conferir(http)
            var resposta = Resposta(codigo: http.statusCode, sessao: http.value(forHTTPHeaderField: "Mcp-Session-Id"))
            if dados != nil {
                let eventos = http.value(forHTTPHeaderField: "Content-Type")?.lowercased().contains("text/event-stream") == true
                resposta.corpo = eventos ? try await lerEventos(bytes, id: numero) : try await lerJSON(bytes)
            }
            return resposta
        } catch let e as FalhaDaFerramenta { throw e } catch let e as URLError {
            switch e.code {
            case .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateNotYetValid, .serverCertificateHasUnknownRoot, .secureConnectionFailed, .appTransportSecurityRequiresSecureConnection:
                throw FalhaDaFerramenta("A conexão com o serviço não é segura. Nada foi enviado.")
            case .notConnectedToInternet, .dataNotAllowed: throw FalhaDaFerramenta("O iPhone está sem internet.")
            case .cannotFindHost: throw FalhaDaFerramenta("Não achei esse endereço. Confira se está certo.")
            case .cancelled: throw CancellationError()
            default: throw FalhaDaFerramenta("O serviço não respondeu. Tente de novo.")
            }
        }
    }

    private func conferir(_ r: HTTPURLResponse) throws {
        switch r.statusCode {
        case 300..<400: throw FalhaDaFerramenta("O serviço mandou para outro endereço. Use o endereço final.")
        case 401 where segredo.chave == nil:
            let login = r.value(forHTTPHeaderField: "WWW-Authenticate")?.lowercased().contains("resource_metadata") == true
            throw FalhaDaFerramenta(login ? "Este serviço exige login próprio (OAuth), que o Bino ainda não faz." : "O serviço pede uma chave.")
        case 401, 403: throw FalhaDaFerramenta(segredo.chave == nil ? "O serviço recusou o acesso." : "O serviço recusou a chave.")
        case 429: throw FalhaDaFerramenta("O serviço recebeu pedidos demais. Tente mais tarde.")
        default: break
        }
    }

    private func lerJSON(_ bytes: URLSession.AsyncBytes) async throws -> ValorJSON? {
        var d = Data()
        for try await b in bytes {
            d.append(b)
            guard d.count <= Self.maximoDeBytes else { throw FalhaDaFerramenta("A resposta do serviço é grande demais.") }
        }
        return try? ValorJSON(json: d)
    }

    /// Para na resposta deste pedido, sem esperar o serviço fechar. Avisos e pedidos do serviço são ignorados.
    private func lerEventos(_ bytes: URLSession.AsyncBytes, id: Int) async throws -> ValorJSON? {
        var linha = Data(), dados = "", total = 0
        for try await b in bytes {
            total += 1
            guard total <= Self.maximoDeBytes else { throw FalhaDaFerramenta("A resposta do serviço é grande demais.") }
            guard b == 10 else { linha.append(b); continue }
            if linha.last == 13 { linha.removeLast() }
            let t = String(decoding: linha, as: UTF8.self)
            linha = Data()
            if t.hasPrefix("data:") {
                dados += (dados.isEmpty ? "" : "\n") + t.dropFirst(t.hasPrefix("data: ") ? 6 : 5)
            } else if t.isEmpty {
                if let v = try? ValorJSON(json: Data(dados.utf8)), v["id"] == .inteiro(id), v["result"] != nil || v["error"] != nil { return v }
                dados = ""
            }
        }
        return nil
    }

    static func cabecalho(_ nome: String) -> String {
        let simples = nome.unicodeScalars.allSatisfy { $0.value > 32 && $0.value < 127 } && !nome.hasPrefix("=?base64?")
        return simples ? nome : "=?base64?\(Data(nome.utf8).base64EncodedString())?="
    }
}
