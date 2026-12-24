import Foundation
import Observation

/// Resposta montada no iPhone: pelas regras locais ou pela conversa com a IA.
struct RespostaLocal: Equatable, Sendable {
    var texto: String
    var ferramenta: String
    var fonte: String?
    var rascunho: RascunhoDaFerramenta?
    /// A ferramenta existe, mas ainda não foi conectada.
    var faltaConectar = false
    var falhou = false
    var acao: AcaoDoBino?
    var ia = false
    /// Ferramenta que salva o rascunho, quando não é a única usada.
    var donaDoRascunho: String?
    /// Algo que a pessoa precisa saber, mesmo que a IA não conte.
    var aviso: String?

    var temRascunho: Bool { rascunho != nil || acao != nil }
    mutating func limparRascunho() { (rascunho, acao) = (nil, nil) }
}

/// As ferramentas do Bino e quais a pessoa conectou.
@MainActor @Observable
final class CadastroDeFerramentas {
    private(set) var ferramentas: [any Ferramenta]
    private(set) var ligadas: Set<String>
    /// Resposta da pessoa sobre a IA usar cada ferramenta pessoal. Sem resposta, não usa.
    private(set) var aceites: [String: Bool]
    @ObservationIgnored let canal: CanalDoServidor
    let agendaNoCarro: AgendaNoCarro?

    @ObservationIgnored private let escolha: any EscolheFerramenta
    @ObservationIgnored private let preferencias: UserDefaults
    @ObservationIgnored private let cofreDosServicos: (any CofreDosServicos)?
    @ObservationIgnored private let configuracaoDosServicos: URLSessionConfiguration
    private static let chave = "ferramentasLigadas", chaveDosAceites = "ferramentasAceitasNaIA", chaveDosServicos = "servicosAdicionados"

    init(_ ferramentas: [any Ferramenta], escolha: any EscolheFerramenta = EscolhaPorRegras(), preferencias: UserDefaults = .standard, canal: CanalDoServidor = .init(),
         cofreDosServicos: (any CofreDosServicos)? = nil, configuracaoDosServicos: URLSessionConfiguration = ClienteDoPainel.configuracaoPadrao, agendaNoCarro: AgendaNoCarro? = nil) {
        self.agendaNoCarro = agendaNoCarro
        (self.cofreDosServicos, self.configuracaoDosServicos) = (cofreDosServicos, configuracaoDosServicos)
        self.canal = canal
        self.ferramentas = ferramentas
        self.escolha = escolha
        self.preferencias = preferencias
        ligadas = Set(preferencias.stringArray(forKey: Self.chave) ?? [])
        aceites = preferencias.dictionary(forKey: Self.chaveDosAceites) as? [String: Bool] ?? [:]
        // O Keychain sobrevive à remoção do app: sem a ferramenta ligada, a senha não fica.
        for f in ferramentas where f.ligacao == .conectavel && !ligadas.contains(f.id) { f.desligar() }
        if let cofreDosServicos {
            let guardados = (try? JSONDecoder().decode([ServicoGuardado].self, from: preferencias.data(forKey: Self.chaveDosServicos) ?? Data())) ?? []
            for id in cofreDosServicos.ids() where !guardados.contains(where: { $0.id == id }) { cofreDosServicos.apagar(id) }
            for g in guardados { incluir(FerramentaServico(g, cofre: cofreDosServicos, configuracao: configuracaoDosServicos)) }
        }
    }

    /// Ferramenta nova entra nesta lista.
    static func padrao(preferencias: UserDefaults = .standard) -> CadastroDeFerramentas {
        let calendario = CalendarioDoIPhone(), canal = CanalDoServidor()
        return CadastroDeFerramentas([
            FerramentaCentral(canal: canal), FerramentaInternet(canal: canal), FerramentaClima(preferencias: preferencias),
            FerramentaAgenda(calendario: calendario), FerramentaListas(calendario: calendario), FerramentaEmail(),
        ], preferencias: preferencias, canal: canal, cofreDosServicos: CofreDosServicosNoKeychain(),
           agendaNoCarro: AgendaNoCarro(calendario: calendario, preferencias: preferencias))
    }

    /// Nula sem a pessoa ter conectado a Agenda.
    var agendaLigada: FerramentaAgenda? {
        ferramentas.lazy.compactMap { $0 as? FerramentaAgenda }.first { ligada($0) && $0.temAcesso }
    }

    // MARK: Serviços adicionados pelo endereço

    /// O servidor do carro aceita 30 funções por pergunta, somando as do Bino.
    static let maximoDeFuncoes = 30
    /// Os esquemas dos serviços vão em toda pergunta, e o pedido tem limite de tamanho.
    private static let maximoDosServicos = 50_000

    var servicos: [FerramentaServico] { ferramentas.compactMap { $0 as? FerramentaServico } }
    var podeAdicionar: Bool { cofreDosServicos != nil }

    /// Conta também as ferramentas do Bino ainda desligadas, para sempre caberem.
    var vagas: Int {
        let doBino = ferramentas.filter { !($0 is FerramentaServico) }.flatMap(\.funcoes).filter { !$0.soNoIPhone }.count
        return max(0, Self.maximoDeFuncoes - doBino - servicos.reduce(0) { $0 + $1.guardado.ligadas.count })
    }

    /// Só depois do aceite na tela. Todas as funções começam desligadas.
    func adicionar(nome: String, endereco: String, chave: String) async throws -> FerramentaServico {
        guard let cofreDosServicos else { throw FalhaDaFerramenta("Não consigo adicionar ferramentas agora.") }
        let nome = TextoDeFora.linha(nome, 30)
        func repetido() -> Bool { ferramentas.contains { $0.nome.compare(nome, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame } }
        guard !nome.isEmpty else { throw FalhaDaFerramenta("Dê um nome para a ferramenta.") }
        guard !repetido() else { throw FalhaDaFerramenta("Já existe uma ferramenta com esse nome.") }
        let segredo = try SegredoDoServico(endereco: endereco, chave: chave)
        let (funcoes, recusadas) = try await ClienteMCP.usar(segredo, configuracao: configuracaoDosServicos) { try await $0.funcoes() }
        guard !funcoes.isEmpty else { throw FalhaDaFerramenta("O serviço não tem nenhuma função que o Bino possa usar.") }
        guard !repetido() else { throw FalhaDaFerramenta("Já existe uma ferramenta com esse nome.") }
        let id = "mcp" + UUID().uuidString.prefix(6).lowercased()
        try cofreDosServicos.salvar(segredo, em: id)
        let f = FerramentaServico(.init(id: id, nome: nome, site: segredo.site), cofre: cofreDosServicos, configuracao: configuracaoDosServicos, disponiveis: funcoes, recusadas: recusadas)
        incluir(f)
        guardar(ligadas.union([id]))
        guardarServicos()
        responderAceite(true, para: f)
        return f
    }

    /// Devolve o que impediu, em frase para a pessoa.
    func mudar(_ funcao: FuncaoDoServico, em s: FerramentaServico, ligada: Bool) -> String? {
        if ligada, !s.ligada(funcao) {
            guard vagas > 0 else { return "O Bino usa até \(Self.maximoDeFuncoes) funções ao todo, contando as dele. Desligue outra antes." }
            let tamanho = servicos.flatMap(\.guardado.ligadas).reduce(funcao.parametros.utf8.count + funcao.descricao.utf8.count) { $0 + $1.parametros.utf8.count + $1.descricao.utf8.count }
            guard tamanho <= Self.maximoDosServicos else { return "As funções ligadas ficaram grandes demais juntas. Desligue outra antes." }
        }
        s.mudar(funcao, ligada: ligada)
        return nil
    }

    private func incluir(_ f: FerramentaServico) {
        f.aoMudar = { [weak self] in self?.guardarServicos() }
        ferramentas.append(f)
    }

    private func guardarServicos() { preferencias.set(try? JSONEncoder().encode(servicos.map(\.guardado)), forKey: Self.chaveDosServicos) }

    func ligada(_ f: any Ferramenta) -> Bool {
        switch f.ligacao {
        case .sempre: true
        case .conectavel: ligadas.contains(f.id) && f.temAcesso
        case .emBreve: false
        }
    }

    /// Devolve o que impediu, em frase para a pessoa.
    func conectar(_ f: any Ferramenta) async -> String? {
        guard f.ligacao == .conectavel else { return nil }
        do {
            try await f.conectar()
            guardar(ligadas.union([f.id]))
            if f is FerramentaAgenda { agendaNoCarro?.mudar(true) }
            return nil
        } catch {
            return (error as? FalhaDaFerramenta)?.mensagem ?? "Não consegui conectar agora."
        }
    }

    func desligar(_ f: any Ferramenta) {
        guardar(ligadas.subtracting([f.id]))
        f.desligar()
        if f is FerramentaAgenda { agendaNoCarro?.mudar(false) }
        responderAceite(nil, para: f)
        if let s = f as? FerramentaServico {
            s.aoMudar = {}
            ferramentas.removeAll { $0.id == s.id }
            guardarServicos()
        }
    }

    func responderAceite(_ aceita: Bool?, para f: any Ferramenta) {
        aceites[f.id] = aceita
        preferencias.set(aceites, forKey: Self.chaveDosAceites)
    }

    /// Conectadas antes de a IA existir: a pessoa ainda não disse se a IA pode usar.
    var semResposta: [any Ferramenta] { ferramentas.filter { $0.pessoal && ligada($0) && aceites[$0.id] == nil } }

    private func iaPodeUsar(_ f: any Ferramenta) -> Bool { ligada(f) && (!f.pessoal || aceites[f.id] == true) }

    var funcoesDaIA: [FuncaoDaFerramenta] { ferramentas.filter(iaPodeUsar).flatMap(\.funcoes).filter { !$0.soNoIPhone } }

    func daIA(_ nome: String) -> (any Ferramenta, FuncaoDaFerramenta)? {
        for f in ferramentas where iaPodeUsar(f) {
            if let funcao = f.funcoes.first(where: { $0.nome == nome && !$0.soNoIPhone }) { return (f, funcao) }
        }
        return nil
    }

    /// Com a IA ligada, as regras locais ainda respondem o que ela não pode ver.
    func responderSemIA(_ pergunta: String, agora: Date = .now) async -> RespostaLocal? {
        guard let chamada = await escolha.escolher(pergunta, entre: ferramentas.flatMap(\.funcoes), agora: agora), daIA(chamada.funcao) == nil else { return nil }
        return await responder(pergunta, agora: agora)
    }

    private func guardar(_ novas: Set<String>) {
        ligadas = novas
        preferencias.set(novas.sorted(), forKey: Self.chave)
    }

    /// Nulo: nenhuma ferramenta do iPhone serve, e a pergunta segue para o servidor.
    func responder(_ pergunta: String, agora: Date = .now) async -> RespostaLocal? {
        guard let chamada = await escolha.escolher(pergunta, entre: ferramentas.flatMap(\.funcoes), agora: agora),
              let f = ferramentas.first(where: { $0.funcoes.contains { $0.nome == chamada.funcao } }),
              let funcao = f.funcoes.first(where: { $0.nome == chamada.funcao })
        else { return nil }
        // Desligada também responde aqui: a pergunta pessoal não vai ao servidor por engano.
        guard ligada(f) else { return RespostaLocal(texto: "Para isso, conecte \(f.nome) em Ajustes do Bino.", ferramenta: f.nome, faltaConectar: true) }
        do {
            switch try await f.executar(chamada.funcao, argumentos: chamada.argumentos, agora: agora) {
            case .texto(let texto, let fonte): return RespostaLocal(texto: texto, ferramenta: f.nome, fonte: fonte)
            case .rascunho(let r):
                guard funcao.altera else { throw FalhaDaFerramenta("Não consegui fazer isso.") }
                return RespostaLocal(texto: "Confira e toque em Salvar.", ferramenta: f.nome, rascunho: r)
            case .acao(let acao):
                guard funcao.altera else { throw FalhaDaFerramenta("Não consegui fazer isso.") }
                return RespostaLocal(texto: acao.frase, ferramenta: f.nome, acao: acao)
            }
        } catch {
            return RespostaLocal(texto: (error as? FalhaDaFerramenta)?.mensagem ?? "Não consegui usar \(f.nome) agora.", ferramenta: f.nome, falhou: true)
        }
    }

    func salvar(_ rascunho: RascunhoDaFerramenta, em nome: String) async throws {
        guard let f = ferramentas.first(where: { $0.nome == nome }), ligada(f) else { throw FalhaDaFerramenta("Conecte \(nome) em Ajustes do Bino.") }
        try await f.salvar(rascunho)
    }
}
