import Foundation
import Network

enum FalhaDoEmail: Error, Equatable {
    /// O provedor recusou o email ou a senha de app.
    case acesso
    case semResposta
    /// A caixa mudou, e o número do email não vale mais.
    case mudou
}

/// Leitura por IMAP com TLS. Só existem os comandos de `Comando`: nenhum altera a caixa, e nada do que passa aqui vai para log.
actor ClienteIMAP {
    enum Criterio: Equatable, Sendable {
        case todos, naoLidos, remetente(String), assunto(String), desde(Date), antes(Date)
    }

    private enum Comando {
        case entrar(usuario: String, senha: String)
        /// EXAMINE abre só para leitura.
        case abrirCaixa
        case buscar([Criterio])
        /// PEEK não marca como lido.
        case resumos(String)
        case estrutura(UInt32)
        case parte(UInt32, String, bytes: Int)
        case sair
    }

    private enum Pedaco { case texto(String), literal(Data) }

    private let conexao: NWConnection
    private var entrada = Data()
    private var recebidos = 0
    private var numero = 0
    private var validade = ""
    private static let maximoRecebido = 4_000_000

    private init(servidor: String, porta: UInt16, parametros: NWParameters) {
        conexao = NWConnection(host: .init(servidor), port: .init(rawValue: porta)!, using: parametros)
    }

    /// TLS com o certificado conferido pelo iOS. Só os testes passam outros parâmetros.
    static var tls: NWParameters {
        let t = NWProtocolTLS.Options()
        sec_protocol_options_set_min_tls_protocol_version(t.securityProtocolOptions, .TLSv12)
        return NWParameters(tls: t)
    }

    /// Conecta, entra, abre a caixa só para leitura, usa e sai.
    static func sessao<T: Sendable>(
        servidor: String, porta: UInt16, usuario: String, senha: String, parametros: NWParameters, prazo: Duration = .seconds(25),
        _ uso: @Sendable (ClienteIMAP) async throws -> T
    ) async throws -> T {
        let cliente = ClienteIMAP(servidor: servidor, porta: porta, parametros: parametros)
        let conexao = cliente.conexao
        let relogio = Task {
            try await Task.sleep(for: prazo)
            conexao.cancel()
        }
        defer {
            relogio.cancel()
            conexao.cancel()
        }
        return try await withTaskCancellationHandler {
            try await cliente.entrar(usuario: usuario, senha: senha)
            let r = try await uso(cliente)
            _ = try? await cliente.executar(.sair)
            return r
        } onCancel: { conexao.cancel() }
    }

    private func entrar(usuario: String, senha: String) async throws {
        try await ligar()
        guard case .texto(let ola)? = try await resposta().first, ola.uppercased().hasPrefix("* OK") else { throw FalhaDoEmail.semResposta }
        do { _ = try await executar(.entrar(usuario: usuario, senha: senha)) } catch Recusa.no { throw FalhaDoEmail.acesso }
        _ = try await executar(.abrirCaixa)
    }

    // MARK: O que o app usa

    /// Os mais novos primeiro.
    func resumos(_ criterios: [Criterio], maximo: Int) async throws -> [ResumoDeEmail] {
        let achados = try await executar(.buscar(criterios)).flatMap { linha -> [UInt32] in
            linha.count > 1 && linha[1].palavra == "SEARCH" ? linha.dropFirst(2).compactMap { $0.palavra.flatMap { UInt32($0) } } : []
        }
        let uids = Array(achados.sorted().suffix(maximo))
        guard !uids.isEmpty else { return [] }
        return try await executar(.resumos(uids.map(String.init).joined(separator: ","))).compactMap(campos)
            .compactMap { resumo($0) }.sorted { $0.uid > $1.uid }
    }

    func ler(_ id: String) async throws -> EmailLido {
        let partes = id.split(separator: ".")
        guard partes.count == 2, let uid = UInt32(partes[1]) else { throw FalhaDaFerramenta("Não achei esse email.") }
        guard partes[0] == validade else { throw FalhaDoEmail.mudou }
        guard let c = try await executar(.estrutura(uid)).compactMap(campos).first(where: { $0["UID"]?.palavra == String(uid) }), let r = resumo(c) else {
            throw FalhaDaFerramenta("Esse email não está mais na caixa de entrada.")
        }
        guard let parte = c["BODYSTRUCTURE"].flatMap(ParteDeTexto.escolher) else { return EmailLido(resumo: r, texto: "") }
        let corpo = try await executar(.parte(uid, parte.numero, bytes: parte.html ? 200_000 : 40_000)).compactMap(campos)
            .compactMap { $0.first { $0.key.hasPrefix("BODY[") }?.value.dados }.first ?? Data()
        return EmailLido(resumo: r, texto: parte.texto(corpo))
    }

    private func resumo(_ c: [String: No]) -> ResumoDeEmail? {
        guard let uid = c["UID"]?.palavra.flatMap({ UInt32($0) }) else { return nil }
        let cabecalho = c.first { $0.key.hasPrefix("BODY[HEADER") }?.value.dados ?? Data()
        let lidos = c["FLAGS"]?.filhos.contains { $0.palavra?.uppercased() == "\\SEEN" } ?? false
        return ResumoDeEmail(
            validade: validade, uid: uid, remetente: TextoDoEmail.campo("From", em: cabecalho), assunto: TextoDoEmail.campo("Subject", em: cabecalho),
            data: (c["INTERNALDATE"]?.palavra).flatMap(Self.data), lido: lidos
        )
    }

    /// "* 12 FETCH (UID 5 FLAGS () ...)" vira um dicionário.
    private func campos(_ linha: [No]) -> [String: No]? {
        guard linha.count > 3, linha[2].palavra?.uppercased() == "FETCH" else { return nil }
        let f = linha[3].filhos
        var d: [String: No] = [:]
        for i in stride(from: 0, to: f.count - 1, by: 2) { if let k = f[i].palavra { d[k.uppercased()] = f[i + 1] } }
        return d
    }

    private static func formato(_ f: String) -> DateFormatter {
        let d = DateFormatter()
        d.locale = Locale(identifier: "en_US_POSIX")
        d.dateFormat = f
        return d
    }

    private static func data(_ t: String) -> Date? { formato("d-MMM-yyyy HH:mm:ss Z").date(from: t.trimmingCharacters(in: .whitespaces)) }

    // MARK: Protocolo

    private enum Recusa: Error { case no }

    private func montar(_ comando: Comando) -> [Pedaco] {
        switch comando {
        case .entrar(let usuario, let senha): return [.texto("LOGIN "), valor(usuario), .texto(" "), valor(senha)]
        case .abrirCaixa: return [.texto("EXAMINE INBOX")]
        case .buscar(let criterios):
            let partes = criterios.map { c -> [Pedaco] in
                switch c {
                case .todos: [.texto(" ALL")]
                case .naoLidos: [.texto(" UNSEEN")]
                case .remetente(let t): [.texto(" FROM "), valor(t)]
                case .assunto(let t): [.texto(" SUBJECT "), valor(t)]
                case .desde(let d): [.texto(" SINCE \(Self.formato("d-MMM-yyyy").string(from: d))")]
                case .antes(let d): [.texto(" BEFORE \(Self.formato("d-MMM-yyyy").string(from: d))")]
                }
            }.flatMap { $0 }
            let acentos = partes.contains { if case .literal = $0 { true } else { false } }
            return [.texto("UID SEARCH\(acentos ? " CHARSET UTF-8" : "")")] + partes
        case .resumos(let uids): return [.texto("UID FETCH \(uids) (UID FLAGS INTERNALDATE BODY.PEEK[HEADER.FIELDS (FROM SUBJECT)])")]
        case .estrutura(let uid): return [.texto("UID FETCH \(uid) (UID FLAGS INTERNALDATE BODYSTRUCTURE BODY.PEEK[HEADER.FIELDS (FROM SUBJECT)])")]
        case .parte(let uid, let parte, let bytes): return [.texto("UID FETCH \(uid) (UID BODY.PEEK[\(parte)]<0.\(bytes)>)")]
        case .sair: return [.texto("LOGOUT")]
        }
    }

    /// Sem quebra de linha, um valor nunca vira outro comando. Com acento, vai como literal.
    private func valor(_ t: String) -> Pedaco {
        let limpo = String(String.UnicodeScalarView(t.unicodeScalars.filter { $0.value >= 32 && $0.value != 127 }))
        guard limpo.unicodeScalars.allSatisfy(\.isASCII) else { return .literal(Data(limpo.utf8)) }
        return .texto("\"\(limpo.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\""))\"")
    }

    @discardableResult
    private func executar(_ comando: Comando) async throws -> [[No]] {
        numero += 1
        let marca = "B\(numero)"
        var linha = marca + " "
        for p in montar(comando) {
            switch p {
            case .texto(let t): linha += t
            case .literal(let d):
                try await enviar(Data("\(linha){\(d.count)}\r\n".utf8))
                while true {
                    guard case .texto(let t)? = try await resposta().first else { throw FalhaDoEmail.semResposta }
                    if t.hasPrefix("+") { break }
                    if t.hasPrefix(marca) { throw Recusa.no }
                }
                try await enviar(d)
                linha = ""
            }
        }
        try await enviar(Data("\(linha)\r\n".utf8))
        var dados: [[No]] = []
        while true {
            let r = try await resposta()
            guard case .texto(let primeira)? = r.first else { throw FalhaDoEmail.semResposta }
            let palavras = primeira.split(separator: " ", maxSplits: 2).map { $0.uppercased() }
            guard palavras.count > 1 else { continue }
            if palavras[0] == marca {
                guard palavras[1] == "OK" else { throw Recusa.no }
                return dados
            }
            switch palavras[1] {
            case "BYE":
                if case .sair = comando { continue }
                throw FalhaDoEmail.semResposta
            case "OK", "NO", "BAD", "PREAUTH", "CAPABILITY":
                if let v = primeira.range(of: #"(?i)(?<=\[UIDVALIDITY )\d+"#, options: .regularExpression) { validade = String(primeira[v]) }
            default: dados.append(No.ler(r.map { if case .texto(let t) = $0 { .linha(t) } else if case .literal(let d) = $0 { .literal(d) } else { .linha("") } }))
            }
        }
    }

    // MARK: Rede

    private func ligar() async throws {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, any Error>) in
            let vez = UmaVez(c)
            conexao.stateUpdateHandler = { estado in
                switch estado {
                case .ready: vez.terminar(nil)
                // "waiting" é falta de rede ou TLS recusado: não fica esperando.
                case .waiting, .failed, .cancelled: vez.terminar(FalhaDoEmail.semResposta)
                default: break
                }
            }
            conexao.start(queue: .global(qos: .userInitiated))
        }
    }

    private func enviar(_ d: Data) async throws {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, any Error>) in
            conexao.send(content: d, completion: .contentProcessed { $0 == nil ? c.resume() : c.resume(throwing: FalhaDoEmail.semResposta) })
        }
    }

    private func receber() async throws {
        let d: Data = try await withCheckedThrowingContinuation { c in
            conexao.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { d, _, _, _ in
                if let d, !d.isEmpty { c.resume(returning: d) } else { c.resume(throwing: FalhaDoEmail.semResposta) }
            }
        }
        recebidos += d.count
        guard recebidos <= Self.maximoRecebido else { throw FalhaDoEmail.semResposta }
        entrada.append(d)
    }

    private func tirar(_ n: Int) -> Data {
        let d = Data(entrada.prefix(n))
        entrada = Data(entrada.dropFirst(n))
        return d
    }

    /// Uma resposta inteira: linhas e, no meio delas, os literais "{n}".
    private func resposta() async throws -> [Pedaco] {
        var pedacos: [Pedaco] = []
        while true {
            var visto = 0
            var fim: Int?
            while fim == nil {
                fim = entrada.dropFirst(visto).firstIndex(of: 10)
                if fim == nil {
                    visto = max(0, entrada.count - 1)
                    try await receber()
                }
            }
            var linha = TextoDoEmail.utf8OuLatin1(tirar(fim! + 1))
            while linha.last?.isNewline == true { linha.removeLast() }
            guard let m = linha.range(of: #"\{\d{1,8}\}$"#, options: .regularExpression), let n = Int(linha[m].dropFirst().dropLast()) else {
                return pedacos + [.texto(linha)]
            }
            guard n <= Self.maximoRecebido else { throw FalhaDoEmail.semResposta }
            while entrada.count < n { try await receber() }
            linha.removeSubrange(m)
            pedacos += [.texto(linha), .literal(tirar(n))]
        }
    }
}

private final class UmaVez: @unchecked Sendable {
    private let trava = NSLock()
    private var espera: CheckedContinuation<Void, any Error>?

    init(_ c: CheckedContinuation<Void, any Error>) { espera = c }

    func terminar(_ erro: (any Error)?) {
        let c = trava.withLock { defer { espera = nil }; return espera }
        if let erro { c?.resume(throwing: erro) } else { c?.resume() }
    }
}
