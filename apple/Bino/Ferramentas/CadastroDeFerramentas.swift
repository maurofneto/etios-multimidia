import Foundation
import Observation

/// Resposta dada no próprio iPhone, sem passar pelo servidor.
struct RespostaLocal: Equatable, Sendable {
    var texto: String
    var ferramenta: String
    var fonte: String?
    var rascunho: RascunhoDaFerramenta?
    /// A ferramenta existe, mas ainda não foi conectada.
    var faltaConectar = false
    var falhou = false
}

/// As ferramentas do Bino e quais a pessoa conectou.
@MainActor @Observable
final class CadastroDeFerramentas {
    let ferramentas: [any Ferramenta]
    private(set) var ligadas: Set<String>

    @ObservationIgnored private let escolha: any EscolheFerramenta
    @ObservationIgnored private let preferencias: UserDefaults
    private static let chave = "ferramentasLigadas"

    init(_ ferramentas: [any Ferramenta], escolha: any EscolheFerramenta = EscolhaPorRegras(), preferencias: UserDefaults = .standard) {
        self.ferramentas = ferramentas
        self.escolha = escolha
        self.preferencias = preferencias
        ligadas = Set(preferencias.stringArray(forKey: Self.chave) ?? [])
    }

    /// Ferramenta nova entra nesta lista.
    static func padrao(preferencias: UserDefaults = .standard) -> CadastroDeFerramentas {
        let calendario = CalendarioDoIPhone()
        return CadastroDeFerramentas([
            FerramentaCentral(), FerramentaInternet(), FerramentaClima(preferencias: preferencias),
            FerramentaAgenda(calendario: calendario), FerramentaListas(calendario: calendario), FerramentaEmail(),
        ], preferencias: preferencias)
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

    func desligar(_ f: any Ferramenta) { guardar(ligadas.subtracting([f.id])) }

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
