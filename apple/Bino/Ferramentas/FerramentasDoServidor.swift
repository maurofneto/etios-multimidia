import Foundation

/// Leva os pedidos de ferramenta ao servidor do carro. Só existe com o carro conectado.
@MainActor
final class CanalDoServidor {
    var envio: EnvioAoPainel?

    private struct Pedido: Encodable { let nome: String, entrada: ValorJSON }
    private struct Volta: Decodable { let ok: Bool; var resultado: ValorJSON?; var erro: String? }

    func usar(_ nome: String, _ entrada: Data) async throws -> ValorJSON {
        guard let envio else { throw FalhaDaFerramenta("O carro não está conectado.") }
        let volta: Volta
        do { volta = try await envio.enviar(Pedido(nome: nome, entrada: try ValorJSON(json: entrada)), para: .ferramenta, como: Volta.self) } catch {
            throw FalhaDaFerramenta(error as? ErroDoEnvio == .semPermissao ? "Este iPhone não tem permissão para isso no painel." : "O servidor do carro não respondeu.")
        }
        guard volta.ok, let resultado = volta.resultado else { throw FalhaDaFerramenta(volta.erro.map { String($0.prefix(300)) } ?? "O servidor não conseguiu.") }
        return resultado
    }
}

final class FerramentaCentral: Ferramenta {
    let id = "central", nome = "Central", icone = "car.fill"
    let descricao = "Tanque, viagens, gastos, manutenção, destino e comandos. Responde pelo servidor do carro. A localização do carro nunca vai para a IA."
    let ligacao = LigacaoDaFerramenta.sempre
    private let canal: CanalDoServidor

    init(canal: CanalDoServidor) { self.canal = canal }

    /// Funções que só preparam uma tela, e a ação que cada uma vira.
    private static let acoes = ["destino_preparar": "destino", "abastecimento_preparar": "abastecimento", "comando_preparar": "comando", "tela_preparar": "abrir_tela"]

    let funcoes = [
        FuncaoDaFerramenta(
            nome: "carro_consultar", descricao: "Lê dados do carro no servidor, com a idade da leitura. A localização do carro não está disponível aqui.",
            parametros: #"{"type":"object","properties":{"assunto":{"type":"string","enum":["combustivel","manutencao","viagens","gastos","direcao","geral"]}},"required":["assunto"]}"#,
            altera: false, fazendo: "Consultando o carro"
        ),
        FuncaoDaFerramenta(
            nome: "carro_onde", descricao: "Mostra onde achar o lugar em que o carro parou.", parametros: #"{"type":"object","properties":{}}"#,
            altera: true, soNoIPhone: true
        ),
        FuncaoDaFerramenta(
            nome: "destino_preparar", descricao: "Prepara um destino para a pessoa enviar à central. Use fav para casa ou trabalho, ou texto para buscar um lugar ou endereço.",
            parametros: #"{"type":"object","properties":{"texto":{"type":"string","description":"Lugar ou endereço, até 80 caracteres"},"fav":{"type":"string","enum":["casa","trab"]}}}"#,
            altera: true, fazendo: "Preparando o destino"
        ),
        FuncaoDaFerramenta(
            nome: "abastecimento_preparar", descricao: "Preenche o registro de um abastecimento para a pessoa salvar. Passe só o que ela disse.",
            parametros: #"{"type":"object","properties":{"litros":{"type":"number"},"preco_litro":{"type":"number","description":"Reais por litro"},"combustivel":{"type":"string","enum":["etanol","gasolina"]}}}"#,
            altera: true, fazendo: "Preenchendo o abastecimento"
        ),
        FuncaoDaFerramenta(
            nome: "comando_preparar", descricao: "Prepara um comando para a pessoa enviar à central: música, voz do mapa, tema da tela ou encerrar a rota.",
            parametros: #"{"type":"object","properties":{"cmd":{"type":"string","enum":[\#(Comando.allCases.map { "\"\($0.rawValue)\"" }.joined(separator: ","))]}},"required":["cmd"]}"#,
            altera: true, fazendo: "Preparando o comando"
        ),
        FuncaoDaFerramenta(
            nome: "tela_preparar", descricao: "Mostra um botão que abre uma tela do app.",
            parametros: #"{"type":"object","properties":{"tela":{"type":"string","enum":["inicio","combustivel","viagens","manutencao","destino","direcao","ajustes"]}},"required":["tela"]}"#,
            altera: true, fazendo: "Preparando a tela"
        ),
    ]

    func executar(_ funcao: String, argumentos: Data, agora: Date) async throws -> ResultadoDaFerramenta {
        if funcao == "carro_onde" { return .acao(.abrirTela(.inicio)) }
        guard let f = Self.acoes[funcao] else { return .texto(String(decoding: try await canal.usar(funcao, argumentos).dados, as: UTF8.self)) }
        guard case .objeto(var o) = try ValorJSON(json: argumentos) else { throw FalhaDaFerramenta("Parâmetros inválidos.") }
        o["f"] = .texto(f)
        if f == "comando" { o["texto"] = .texto(o["cmd"]?.comoTexto.flatMap(Comando.init)?.nome ?? "") }
        // Passa pela mesma leitura das ações do servidor, que recusa o que não conhece.
        guard let acao = try? JSONDecoder().decode(AcaoDoBino.self, from: ValorJSON.objeto(o).dados) else { throw FalhaDaFerramenta("Parâmetros inválidos.") }
        return .acao(acao)
    }
}

final class FerramentaInternet: Ferramenta {
    let id = "internet", nome = "Internet", icone = "globe"
    let descricao = "O servidor do carro pesquisa quando precisa e mostra a fonte."
    let ligacao = LigacaoDaFerramenta.sempre
    let trazConteudoExterno = true
    private let canal: CanalDoServidor

    init(canal: CanalDoServidor) { self.canal = canal }

    let funcoes = [FuncaoDaFerramenta(
        nome: "internet_pesquisar", descricao: "Pesquisa na internet e devolve trechos com título e site. Não coloque dados pessoais da agenda ou das listas na busca.",
        parametros: #"{"type":"object","properties":{"busca":{"type":"string"}},"required":["busca"]}"#,
        altera: false, fazendo: "Pesquisando na internet"
    )]

    func executar(_ funcao: String, argumentos: Data, agora: Date) async throws -> ResultadoDaFerramenta {
        let r = try await canal.usar(funcao, argumentos)
        var vistos = Set<String>()
        let sites = r.textos(de: "site").map { String($0.prefix(80)) }.filter { vistos.insert($0).inserted }.prefix(3)
        return .texto(String(decoding: r.dados, as: UTF8.self), fonte: sites.isEmpty ? nil : sites.joined(separator: ", "))
    }
}

final class FerramentaEmail: Ferramenta {
    let id = "email", nome = "Email", icone = "envelope.fill"
    let descricao = "Ler e escrever mensagens."
    let ligacao = LigacaoDaFerramenta.emBreve
}
