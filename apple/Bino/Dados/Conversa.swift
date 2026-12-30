import Foundation

/// As respostas das rotas do Bino (docs/contrato-iphone.md) são lidas só aqui.
struct SituacaoDaIA: Decodable, Equatable, Sendable {
    var disponivel: Bool
    /// `sem_chave`, `sem_permissao`, `limite` ou `fora_do_ar`.
    var motivo: String?
}

struct SituacaoDoBino: Decodable, Equatable, Sendable {
    var pode_perguntar: Bool?
    /// O servidor consegue ouvir uma pergunta gravada.
    var voz: Bool?
    var ia: Bool?
    /// Nulo: o servidor ainda não tem a IA com ferramentas.
    var iaComFerramentas: SituacaoDaIA?
    /// Falso: a primeira resposta da IA demora uns 12 s.
    var ia_pronta: Bool?

    var dormindo: Bool { ia == true && ia_pronta == false && iaComFerramentas?.disponivel != true }

    private enum Chave: String, CodingKey { case pode_perguntar, voz, ia, ia_pronta, ia_ferramentas }

    /// Um campo da IA fora do formato não impede as perguntas.
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Chave.self)
        pode_perguntar = try c.decodeIfPresent(Bool.self, forKey: .pode_perguntar)
        voz = try? c.decode(Bool.self, forKey: .voz)
        iaComFerramentas = try? c.decode(SituacaoDaIA.self, forKey: .ia_ferramentas)
        ia_pronta = try? c.decode(Bool.self, forKey: .ia_pronta)
        ia = try? c.decode(Bool.self, forKey: .ia)
    }
}

struct PerguntaAoBino: Encodable, Equatable, Sendable {
    static let limite = 300
    var texto: String
    var voz = false
}

struct RespostaDoBino: Decodable, Equatable, Sendable {
    var resposta: String
    /// O que o servidor entendeu da pergunta gravada.
    var texto: String?
    /// "regra", "ferramenta", "ia" ou "internet".
    var fonte: String?
    var site: String?
    var acao: AcaoDoBino?
    /// O servidor respondeu que não deu, com um texto pronto.
    var erro: String?

    /// Nome da ferramenta para a pessoa. A IA sozinha não é ferramenta.
    var ferramenta: String? {
        switch fonte {
        case "internet": "Internet"
        case "regra", "ferramenta": "Central"
        default: nil
        }
    }

    var podeErrar: Bool { fonte == "ia" || fonte == "internet" }

    private enum Chave: String, CodingKey { case ok, erro, texto, resposta, fonte, site, acao }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Chave.self)
        func ler(_ chave: Chave, ate limite: Int) -> String? {
            let t = (try? c.decode(String.self, forKey: chave))?.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.flatMap { $0.isEmpty ? nil : String($0.prefix(limite)) }
        }
        fonte = ler(.fonte, ate: 20)
        texto = ler(.texto, ate: PerguntaAoBino.limite)
        guard try c.decode(Bool.self, forKey: .ok) else {
            resposta = ""
            erro = ler(.erro, ate: 300) ?? "O Bino não conseguiu responder agora."
            return
        }
        resposta = ler(.resposta, ate: 4000) ?? ""
        site = ler(.site, ate: 200)
        // Ação desconhecida ou incompleta é ignorada, sem perder a resposta.
        // Texto da internet é dado, nunca instrução: não abre tela nem oferece comando.
        acao = fonte == "internet" ? nil : try? c.decode(AcaoDoBino.self, forKey: .acao)
    }
}

/// O que o Bino pode abrir no app. Nenhuma ação salva nem envia nada sozinha.
enum AcaoDoBino: Decodable, Equatable, Sendable {
    enum Tela: String, Sendable { case inicio, combustivel, viagens, manutencao, destino, ajustes, direcao }

    case abastecimento(litros: Double?, preco: Double?, combustivel: String?)
    case destino(texto: String, modo: ModoDaRota? = nil)
    case favorito(Favorito, modo: ModoDaRota? = nil)
    case abrirTela(Tela)
    /// Só mostra um botão. Quem envia é a pessoa.
    case comando(Comando, texto: String)
    /// Nunca vem do servidor. Abre a tela de escrever do iPhone.
    case email(EmailPreparado)

    struct Desconhecida: Error {}
    private enum Chave: String, CodingKey { case f, litros, preco_litro, combustivel, texto, fav, tela, cmd, modo }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Chave.self)
        switch try c.decode(String.self, forKey: .f) {
        case "abastecimento":
            self = .abastecimento(
                litros: try? c.decode(Double.self, forKey: .litros), preco: try? c.decode(Double.self, forKey: .preco_litro),
                combustivel: try? c.decode(String.self, forKey: .combustivel)
            )
        case "destino":
            let modo = try? c.decode(ModoDaRota.self, forKey: .modo)
            if let fav = (try? c.decode(String.self, forKey: .fav)).flatMap(Favorito.init) {
                self = .favorito(fav, modo: modo)
            } else {
                let texto = try c.decode(String.self, forKey: .texto).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !texto.isEmpty else { throw Desconhecida() }
                self = .destino(texto: String(texto.prefix(Lugar.limiteDaBusca)), modo: modo)
            }
        case "abrir_tela":
            guard let tela = Tela(rawValue: try c.decode(String.self, forKey: .tela)) else { throw Desconhecida() }
            self = .abrirTela(tela)
        case "comando":
            let texto = try c.decode(String.self, forKey: .texto).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !texto.isEmpty else { throw Desconhecida() }
            self = .comando(try c.decode(Comando.self, forKey: .cmd), texto: String(texto.prefix(80)))
        default:
            throw Desconhecida()
        }
    }
}

extension AcaoDoBino {
    /// Quando a resposta vem das regras do iPhone, sem IA.
    var frase: String { if case .email = self { "Toque para escrever. Quem envia é você." } else { "O lugar onde o carro parou fica no Início, em Localização." } }
}

extension RascunhoDeAbastecimento {
    /// O que o Bino entendeu da frase. O que faltou fica vazio, e quem salva é a pessoa.
    init(litros: Double?, preco: Double?, combustivel: EstadoDoCarro.Combustivel?) {
        func texto(_ v: Double?) -> String { v.map { "\($0)".replacingOccurrences(of: ".", with: ",") } ?? "" }
        self.init(litros: texto(litros), preco: texto(preco), combustivel: combustivel)
    }
}
