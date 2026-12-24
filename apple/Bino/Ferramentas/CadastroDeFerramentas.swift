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

    var temRascunho: Bool { rascunho != nil || acao != nil }
    mutating func limparRascunho() { (rascunho, acao) = (nil, nil) }
}

/// As ferramentas do Bino e quais a pessoa conectou.
@MainActor @Observable
final class CadastroDeFerramentas {
    let ferramentas: [any Ferramenta]
    private(set) var ligadas: Set<String>
    /// Resposta da pessoa sobre a IA usar cada ferramenta pessoal. Sem resposta, não usa.
    private(set) var aceites: [String: Bool]
    @ObservationIgnored let canal: CanalDoServidor

    @ObservationIgnored private let escolha: any EscolheFerramenta
    @ObservationIgnored private let preferencias: UserDefaults
    private static let chave = "ferramentasLigadas", chaveDosAceites = "ferramentasAceitasNaIA"

    init(_ ferramentas: [any Ferramenta], escolha: any EscolheFerramenta = EscolhaPorRegras(), preferencias: UserDefaults = .standard, canal: CanalDoServidor = .init()) {
        self.canal = canal
        self.ferramentas = ferramentas
        self.escolha = escolha
        self.preferencias = preferencias
        ligadas = Set(preferencias.stringArray(forKey: Self.chave) ?? [])
        aceites = preferencias.dictionary(forKey: Self.chaveDosAceites) as? [String: Bool] ?? [:]
        // O Keychain sobrevive à remoção do app: sem a ferramenta ligada, a senha não fica.
        for f in ferramentas where f.ligacao == .conectavel && !ligadas.contains(f.id) { f.desligar() }
    }

    /// Ferramenta nova entra nesta lista.
    static func padrao(preferencias: UserDefaults = .standard) -> CadastroDeFerramentas {
        let calendario = CalendarioDoIPhone(), canal = CanalDoServidor()
        return CadastroDeFerramentas([
            FerramentaCentral(canal: canal), FerramentaInternet(canal: canal), FerramentaClima(preferencias: preferencias),
            FerramentaAgenda(calendario: calendario), FerramentaListas(calendario: calendario), FerramentaEmail(),
        ], preferencias: preferencias, canal: canal)
    }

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
            return nil
        } catch {
            return (error as? FalhaDaFerramenta)?.mensagem ?? "Não consegui conectar agora."
        }
    }

    func desligar(_ f: any Ferramenta) {
        guardar(ligadas.subtracting([f.id]))
        f.desligar()
        responderAceite(nil, para: f)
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
        guard ligada(f) else { return RespostaLocal(texto: "Para isso, conecte \(f.nome) em Ferramentas.", ferramenta: f.nome, faltaConectar: true) }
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
        guard let f = ferramentas.first(where: { $0.nome == nome }), ligada(f) else { throw FalhaDaFerramenta("Conecte \(nome) em Ferramentas.") }
        try await f.salvar(rascunho)
    }
}
