import Foundation
import Network
import Observation

/// Só lê a caixa de entrada, direto do iPhone ao provedor. Escrever abre a tela de email do iPhone, e quem envia é a pessoa.
@MainActor @Observable
final class FerramentaEmail: Ferramenta {
    let id = "email", nome = "Email", icone = "envelope.fill"
    let descricao = "Lê sua caixa de entrada direto do provedor, sem marcar como lido, mover nem apagar. Para escrever, abre a tela de email, e quem envia é você."
    let ligacao = LigacaoDaFerramenta.conectavel
    let pessoal = true

    /// O que a pessoa digita para conectar. A senha sai daqui assim que a conta é guardada.
    var provedor = ProvedorDeEmail.gmail.id
    var email = ""
    var senha = ""

    @ObservationIgnored let provedores: [ProvedorDeEmail]
    @ObservationIgnored private let cofre: any CofreDoEmail
    @ObservationIgnored private let parametros: @Sendable () -> NWParameters
    @ObservationIgnored private var guardada: ContaDeEmail?

    init(cofre: any CofreDoEmail = CofreDoEmailNoKeychain(), provedores: [ProvedorDeEmail] = ProvedorDeEmail.todos, parametros: @escaping @Sendable () -> NWParameters = { ClienteIMAP.tls }) {
        self.cofre = cofre
        self.provedores = provedores
        self.parametros = parametros
    }

    struct Listagem: Codable, Equatable { var nao_lidos: Bool?, maximo: Int?, sem_id: Bool? }
    struct Busca: Codable, Equatable { var remetente: String?, assunto: String?, desde: String?, ate: String?, nao_lidos: Bool?, sem_id: Bool? }
    struct Leitura: Codable, Equatable { var id: String }
    struct Escrita: Codable, Equatable { var para: String?, assunto: String?, texto: String? }

    static let maximo = 10, maximoDoTexto = 4000

    @ObservationIgnored let funcoes = [
        FuncaoDaFerramenta(
            nome: "email_listar", descricao: "Lista os emails mais recentes da caixa de entrada: id, remetente, assunto e data. Não traz o texto.",
            parametros: #"{"type":"object","properties":{"nao_lidos":{"type":"boolean"},"maximo":{"type":"integer","description":"De 1 a 10"}}}"#,
            altera: false, fazendo: "Vendo seus emails"
        ),
        FuncaoDaFerramenta(
            nome: "email_buscar", descricao: "Busca até 10 emails da caixa de entrada por remetente, assunto ou período. Não traz o texto.",
            parametros: #"{"type":"object","properties":{"remetente":{"type":"string","description":"Parte do nome ou do endereço"},"assunto":{"type":"string"},"desde":{"type":"string","description":"2026-12-20"},"ate":{"type":"string","description":"2026-12-24, inclusive"},"nao_lidos":{"type":"boolean"}}}"#,
            altera: false, fazendo: "Procurando nos seus emails"
        ),
        FuncaoDaFerramenta(
            nome: "email_ler", descricao: "Lê o texto de um email pelo id. Só leia o que a pergunta precisa. Códigos de acesso vêm ocultos.",
            parametros: #"{"type":"object","properties":{"id":{"type":"string"}},"required":["id"]}"#, altera: false, fazendo: "Lendo o email"
        ),
        FuncaoDaFerramenta(
            nome: "email_escrever", descricao: "Prepara um email para a pessoa conferir e enviar pela tela do iPhone. Sem o endereço, deixe para em branco.",
            parametros: #"{"type":"object","properties":{"para":{"type":"string","description":"Um endereço de email"},"assunto":{"type":"string"},"texto":{"type":"string"}},"required":["texto"]}"#,
            altera: true, fazendo: "Preparando o email"
        ),
    ]

    private var conta: ContaDeEmail? {
        if guardada == nil { guardada = cofre.ler() }
        return guardada
    }

    var temAcesso: Bool { conta != nil }
    /// Para mostrar qual conta está ligada.
    var endereco: String? { conta?.email }

    func conectar() async throws {
        let endereco = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        // O provedor mostra a senha em grupos separados por espaço.
        let limpa = senha.filter { !$0.isWhitespace }
        guard let p = provedores.first(where: { $0.id == provedor }), EmailPreparado.valido(endereco) else { throw FalhaDaFerramenta("Confira o endereço de email.") }
        guard !limpa.isEmpty else { throw FalhaDaFerramenta("Falta a senha de app.") }
        for usuario in p.usuarios(endereco) {
            let nova = ContaDeEmail(provedor: p.id, email: endereco, usuario: usuario, senha: limpa)
            do {
                try await sessao(nova) { _ in }
                try cofre.salvar(nova)
                (guardada, senha) = (nova, "")
                return
            } catch FalhaDoEmail.acesso { continue } catch let e as FalhaDoEmail { throw Self.frase(e) }
        }
        throw Self.frase(.acesso)
    }

    func desligar() {
        cofre.apagar()
        (guardada, senha) = (nil, "")
    }

    func executar(_ funcao: String, argumentos: Data, agora: Date) async throws -> ResultadoDaFerramenta {
        let d = JSONDecoder()
        if funcao == "email_escrever" { return .acao(.email(EmailPreparado(try d.decode(Escrita.self, from: argumentos)))) }
        guard let conta else { throw FalhaDaFerramenta("Conecte Email em Ajustes do Bino.") }
        do {
            switch funcao {
            case "email_listar":
                let a = try d.decode(Listagem.self, from: argumentos)
                let maximo = min(max(a.maximo ?? Self.maximo, 1), Self.maximo)
                return try await listar(conta, a.nao_lidos == true ? [.naoLidos] : [.todos], maximo, semID: a.sem_id == true, agora)
            case "email_buscar":
                let a = try d.decode(Busca.self, from: argumentos)
                return try await listar(conta, try Self.criterios(a), Self.maximo, semID: a.sem_id == true, agora)
            case "email_ler":
                let id = try d.decode(Leitura.self, from: argumentos).id
                let lido = try await sessao(conta) { try await $0.ler(id) }
                return .texto(Self.texto(lido, agora: agora))
            default: throw FalhaDaFerramenta("Não sei fazer isso ainda.")
            }
        } catch let e as FalhaDoEmail { throw Self.frase(e) }
    }

    private func listar(_ conta: ContaDeEmail, _ criterios: [ClienteIMAP.Criterio], _ maximo: Int, semID: Bool, _ agora: Date) async throws -> ResultadoDaFerramenta {
        let achados = try await sessao(conta) { try await $0.resumos(criterios, maximo: maximo) }
        guard !achados.isEmpty else { return .texto("Nenhum email encontrado.") }
        return .texto(achados.map { Self.linha($0, semID: semID, agora: agora) }.joined(separator: "\n"))
    }

    private func sessao<T: Sendable>(_ c: ContaDeEmail, _ uso: @Sendable (ClienteIMAP) async throws -> T) async throws -> T {
        guard let p = provedores.first(where: { $0.id == c.provedor }) else { throw FalhaDaFerramenta("Conecte Email de novo em Ajustes do Bino.") }
        do {
            return try await ClienteIMAP.sessao(servidor: p.servidor, porta: p.porta, usuario: c.usuario, senha: c.senha, parametros: parametros(), uso)
        } catch let e as FalhaDoEmail { throw e } catch let e as FalhaDaFerramenta { throw e } catch { throw FalhaDaFerramenta("O provedor de email não aceitou o pedido.") }
    }

    static func criterios(_ a: Busca) throws -> [ClienteIMAP.Criterio] {
        func texto(_ t: String?) -> String? { t.map { String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix(100)) }.flatMap { $0.isEmpty ? nil : $0 } }
        var c: [ClienteIMAP.Criterio] = []
        if let t = texto(a.remetente) { c.append(.remetente(t)) }
        if let t = texto(a.assunto) { c.append(.assunto(t)) }
        if let d = DataDoArgumento.ler(a.desde)?.data { c.append(.desde(d)) }
        if let d = DataDoArgumento.ler(a.ate)?.data { c.append(.antes(Calendar.current.date(byAdding: .day, value: 1, to: d)!)) }
        if a.nao_lidos == true { c.append(.naoLidos) }
        guard !c.isEmpty else { throw FalhaDaFerramenta("Diga o remetente, o assunto ou o período.") }
        return c
    }

    private static func quando(_ d: Date?, _ agora: Date) -> String {
        guard let d else { return "" }
        let f = Date.FormatStyle(locale: Locale(identifier: "pt_BR"))
        return Calendar.current.isDate(d, inSameDayAs: agora) ? "hoje, \(d.formatted(f.hour().minute(.twoDigits)))" : d.formatted(f.day().month(.twoDigits).year().hour().minute(.twoDigits))
    }

    private static func linha(_ r: ResumoDeEmail, semID: Bool, agora: Date) -> String {
        let assunto = r.assunto.isEmpty ? "(sem assunto)" : SegredosDoEmail.ocultar(r.assunto)
        let partes = [semID ? nil : "id \(r.id)", r.lido ? nil : "não lido", SegredosDoEmail.ocultar(r.remetente), assunto, quando(r.data, agora)]
        return "• " + partes.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " | ")
    }

    static func texto(_ e: EmailLido, agora: Date) -> String {
        let r = e.resumo
        let assunto = SegredosDoEmail.ocultar(r.assunto, contexto: e.texto)
        let corpo = SegredosDoEmail.ocultar(e.texto, contexto: "\(r.assunto)\n\(r.remetente)")
        let cortado = corpo.count > maximoDoTexto ? "\(corpo.prefix(maximoDoTexto))\n[continua no app de email]" : corpo
        return "De: \(SegredosDoEmail.ocultar(r.remetente))\nAssunto: \(assunto)\nData: \(quando(r.data, agora))\n\n\(cortado.isEmpty ? "(sem texto; pode ter só imagem ou anexo)" : cortado)"
    }

    private static func frase(_ e: FalhaDoEmail) -> FalhaDaFerramenta {
        switch e {
        case .acesso: .init("O provedor recusou o acesso. Use uma senha de app: a senha normal da conta não funciona aqui.")
        case .semResposta: .init("O provedor de email não respondeu. Tente de novo.")
        case .mudou: .init("A caixa de entrada mudou. Liste os emails de novo.")
        }
    }
}

/// O que vai preenchido para a tela de escrever do iPhone.
struct EmailPreparado: Equatable, Sendable {
    var para: String?
    var assunto: String
    var texto: String

    init(_ e: FerramentaEmail.Escrita) {
        para = e.para.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { Self.valido($0) ? $0 : nil }
        assunto = String((e.assunto ?? "").replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).prefix(200))
        texto = String((e.texto ?? "").prefix(5000))
    }

    static func valido(_ t: String) -> Bool { t.count < 255 && t.range(of: #"^[^\s@<>,;:"?&]+@[^\s@<>,;:"?&]+\.[^\s@<>,;:"?&]+$"#, options: .regularExpression) != nil }

    /// Para quem não usa o app Mail da Apple.
    var link: URL? {
        var permitidos = CharacterSet.alphanumerics
        permitidos.insert(charactersIn: "-._~@")
        func p(_ t: String) -> String { t.replacingOccurrences(of: "\n", with: "\r\n").addingPercentEncoding(withAllowedCharacters: permitidos) ?? "" }
        return URL(string: "mailto:\(p(para ?? ""))?subject=\(p(assunto))&body=\(p(texto))")
    }
}
