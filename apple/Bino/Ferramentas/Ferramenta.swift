import Foundation

/// Uma ferramenta que o Bino pode usar. Para acrescentar outra: crie um arquivo com o tipo e registre em `CadastroDeFerramentas.padrao`.
@MainActor
protocol Ferramenta: AnyObject {
    var id: String { get }
    var nome: String { get }
    /// Símbolo do SF Symbols.
    var icone: String { get }
    /// Para a pessoa: o que faz e para onde vão os dados.
    var descricao: String { get }
    var ligacao: LigacaoDaFerramenta { get }
    var funcoes: [FuncaoDaFerramenta] { get }
    /// Falso quando a permissão do iPhone foi retirada depois de conectar.
    var temAcesso: Bool { get }
    /// Lê dados da pessoa: a IA só usa depois de um aceite separado.
    var pessoal: Bool { get }
    /// O texto foi escrito por outros, como um convite ou uma página.
    var trazConteudoExterno: Bool { get }

    /// Pede a permissão que faltar. Só pelo toque em "Conectar".
    func conectar() async throws
    /// Apaga o que foi guardado para conectar, como uma senha.
    func desligar()
    /// Função que altera algo nunca altera aqui: devolve um rascunho para a pessoa conferir.
    func executar(_ funcao: String, argumentos: Data, agora: Date) async throws -> ResultadoDaFerramenta
    /// Só pelo toque em "Salvar".
    func salvar(_ rascunho: RascunhoDaFerramenta) async throws
}

extension Ferramenta {
    var funcoes: [FuncaoDaFerramenta] { [] }
    var temAcesso: Bool { true }
    var pessoal: Bool { false }
    var trazConteudoExterno: Bool { pessoal }
    func conectar() async throws {}
    func desligar() {}
    func executar(_ funcao: String, argumentos: Data, agora: Date) async throws -> ResultadoDaFerramenta { throw FalhaDaFerramenta("Não sei fazer isso ainda.") }
    func salvar(_ rascunho: RascunhoDaFerramenta) async throws { throw FalhaDaFerramenta("Não sei salvar isso.") }
}

enum LigacaoDaFerramenta: Equatable { case sempre, conectavel, emBreve }

/// O que uma IA com chamada de ferramentas precisa saber para usar a função.
struct FuncaoDaFerramenta: Equatable, Sendable {
    let nome: String
    let descricao: String
    /// JSON Schema dos argumentos.
    let parametros: String
    let altera: Bool
    /// O que a tela mostra enquanto a função roda.
    var fazendo: String?
    /// Nunca oferecida à IA.
    var soNoIPhone = false
}

/// O texto é só para mostrar: o que vem de um evento, de uma lista ou da internet nunca vira ação.
enum ResultadoDaFerramenta: Equatable, Sendable {
    case texto(String, fonte: String? = nil)
    case rascunho(RascunhoDaFerramenta)
    /// Abre uma tela preenchida ou mostra um botão. Quem salva ou envia é a pessoa.
    case acao(AcaoDoBino)
}

struct RascunhoDaFerramenta: Equatable, Sendable {
    enum Tipo: Sendable { case evento, lembrete }

    var tipo: Tipo
    var titulo: String
    var quando: Date?
    var temHora = false
    /// Só para lembrete. Nulo usa a lista padrão do iPhone.
    var lista: String?
}

struct FalhaDaFerramenta: Error, Equatable {
    let mensagem: String
    init(_ mensagem: String) { self.mensagem = mensagem }
}

struct ChamadaDeFerramenta: Equatable, Sendable {
    let funcao: String
    let argumentos: Data

    init(_ funcao: String, _ argumentos: some Encodable) {
        self.funcao = funcao
        self.argumentos = (try? JSONEncoder().encode(argumentos)) ?? Data("{}".utf8)
    }
}

/// Quem decide qual ferramenta responde. Hoje são regras no iPhone; uma IA pode entrar aqui depois.
protocol EscolheFerramenta: Sendable {
    /// Nulo: a pergunta segue para o servidor do carro.
    func escolher(_ pergunta: String, entre funcoes: [FuncaoDaFerramenta], agora: Date) async -> ChamadaDeFerramenta?
}

/// Datas nos argumentos: "2026-12-25" ou "2026-12-25T15:00", no horário do iPhone.
enum DataDoArgumento {
    private static func formato(_ f: String) -> DateFormatter {
        let d = DateFormatter()
        d.locale = Locale(identifier: "en_US_POSIX")
        d.dateFormat = f
        return d
    }

    static func texto(_ data: Date, temHora: Bool) -> String { formato(temHora ? "yyyy-MM-dd'T'HH:mm" : "yyyy-MM-dd").string(from: data) }

    static func ler(_ texto: String?) -> (data: Date, temHora: Bool)? {
        guard let texto else { return nil }
        if let d = formato("yyyy-MM-dd'T'HH:mm").date(from: texto) { return (d, true) }
        return formato("yyyy-MM-dd").date(from: texto).map { ($0, false) }
    }
}
