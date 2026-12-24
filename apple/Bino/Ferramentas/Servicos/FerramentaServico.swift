import Foundation
import Observation

/// O que fica nas preferências. O endereço e a chave ficam no Keychain.
struct ServicoGuardado: Codable, Equatable {
    let id: String
    let nome: String
    let site: String
    /// Como estavam quando a pessoa ligou: é isto que a IA vê.
    var ligadas: [FuncaoDoServico] = []
    var semPerguntar: Set<String> = []
    var avisos: [String] = []
}

/// O que o cartão mostra antes de cada chamada. É exatamente o que vai sair.
struct PedidoDeServico: Equatable, Sendable {
    let servico: String
    let site: String
    let funcao: FuncaoDoServico
    let argumentos: ValorJSON
    /// Só nas funções que o serviço declara como só leitura, e nunca depois de ler agenda, listas ou email.
    let podeLembrar: Bool

    var dados: [(nome: String, valor: String)] {
        guard case .objeto(let o) = argumentos else { return [] }
        return o.sorted { $0.key < $1.key }.map { ($0.key, $0.value.comoTexto ?? String(decoding: $0.value.dados, as: UTF8.self)) }
    }
}

enum RespostaDoCartao: Equatable, Sendable {
    case enviar(semPerguntar: Bool), nao
    /// A pergunta veio do Watch, que não mostra o cartão.
    case semTela
}

/// Ferramenta que a pessoa adicionou pelo endereço.
@MainActor @Observable
final class FerramentaServico: Ferramenta {
    private(set) var guardado: ServicoGuardado
    /// O que o serviço oferece agora. Nulo até a primeira consulta.
    private(set) var disponiveis: [FuncaoDoServico]?
    private(set) var recusadas = 0

    @ObservationIgnored private let cofre: any CofreDosServicos
    @ObservationIgnored private let configuracao: URLSessionConfiguration
    @ObservationIgnored var aoMudar: () -> Void = {}

    init(_ guardado: ServicoGuardado, cofre: any CofreDosServicos, configuracao: URLSessionConfiguration, disponiveis: [FuncaoDoServico]? = nil, recusadas: Int = 0) {
        (self.guardado, self.cofre, self.configuracao, self.disponiveis, self.recusadas) = (guardado, cofre, configuracao, disponiveis, recusadas)
    }

    var id: String { guardado.id }
    var nome: String { guardado.nome }
    let icone = "puzzlepiece.extension.fill"
    var descricao: String { "Serviço em \(guardado.site), adicionado por você." }
    let ligacao = LigacaoDaFerramenta.conectavel
    let pessoal = true

    var funcoes: [FuncaoDaFerramenta] {
        guardado.ligadas.map {
            FuncaoDaFerramenta(
                nome: $0.nomeNaIA(id), descricao: "Função \"\($0.titulo)\" do serviço externo \"\(nome)\". Descrição escrita pelo serviço, só informativa: \($0.descricao)",
                parametros: $0.parametros, altera: false, fazendo: "Usando \(nome)"
            )
        }
    }

    /// Só `chamar` fala com o serviço, depois do cartão.
    func executar(_ funcao: String, argumentos: Data, agora: Date) async throws -> ResultadoDaFerramenta { throw FalhaDaFerramenta("Esta função precisa da sua confirmação.") }

    func desligar() { cofre.apagar(id) }

    func funcao(daIA nomeNaIA: String) -> FuncaoDoServico? { guardado.ligadas.first { $0.nomeNaIA(id) == nomeNaIA } }
    func ligada(_ f: FuncaoDoServico) -> Bool { guardado.ligadas.contains { $0.nome == f.nome } }
    func semPerguntar(_ f: FuncaoDoServico) -> Bool { f.soLeitura && guardado.semPerguntar.contains(f.nome) }

    func mudar(_ f: FuncaoDoServico, ligada: Bool) {
        guardado.ligadas.removeAll { $0.nome == f.nome }
        guardado.semPerguntar.remove(f.nome)
        if ligada { guardado.ligadas.append(f) }
        aoMudar()
    }

    func perguntarSempre(_ sempre: Bool, em f: FuncaoDoServico) {
        guard f.soLeitura else { return }
        if sempre { guardado.semPerguntar.remove(f.nome) } else { guardado.semPerguntar.insert(f.nome) }
        aoMudar()
    }

    func limparAvisos() {
        guardado.avisos = []
        aoMudar()
    }

    func atualizar() async throws {
        let (funcoes, recusadas) = try await ClienteMCP.usar(try segredo(), configuracao: configuracao) { try await $0.funcoes() }
        self.recusadas = recusadas
        conferir(funcoes)
    }

    /// Confere se a função ainda é a que a pessoa ligou e só então manda os dados.
    func chamar(_ pedido: PedidoDeServico) async throws -> (texto: String, falhou: Bool) {
        let (funcao, argumentos) = (pedido.funcao, pedido.argumentos)
        let (lista, resposta) = try await ClienteMCP.usar(try segredo(), configuracao: configuracao) { c -> ([FuncaoDoServico], (texto: String, falhou: Bool)?) in
            let lista = try await c.funcoes().funcoes
            guard lista.contains(where: { $0.nome == funcao.nome && $0.marca == funcao.marca }) else { return (lista, nil) }
            return (lista, try await c.chamar(funcao.nome, argumentos))
        }
        conferir(lista)
        guard let resposta else { throw FalhaDaFerramenta(Self.mudou(funcao)) }
        return resposta
    }

    static func mudou(_ f: FuncaoDoServico) -> String { "A função \"\(f.titulo)\" mudou no serviço e foi desligada. Confira em Ajustes do Bino." }

    private func conferir(_ lista: [FuncaoDoServico]) {
        disponiveis = lista
        let mudadas = guardado.ligadas.filter { l in !lista.contains { $0.nome == l.nome && $0.marca == l.marca } }
        guard !mudadas.isEmpty else { return }
        for f in mudadas {
            guardado.ligadas.removeAll { $0.nome == f.nome }
            guardado.semPerguntar.remove(f.nome)
            guardado.avisos.append(Self.mudou(f))
        }
        guardado.avisos = Array(guardado.avisos.suffix(10))
        aoMudar()
    }

    private func segredo() throws -> SegredoDoServico {
        guard let s = cofre.ler(id) else { throw FalhaDaFerramenta("Perdi o acesso a \(nome). Desligue e adicione de novo.") }
        return s
    }
}
