import Foundation

/// Atende o Watch com modelos próprios, para não misturar com a conversa aberta no iPhone.
@MainActor
final class PonteDoWatch {
    private enum Alvo { case destino(AlvoDoDestino, ModoDaRota?), comando(ModeloDaConversa.Fala.ID) }

    private let conversa: ModeloDaConversa
    private let destinos: ModeloDeDestinos
    /// Só o que a última resposta ofereceu pode ser enviado.
    private var alvos: [String: Alvo] = [:]

    init(endereco: EnderecoDoPainel, configuracao: URLSessionConfiguration, ferramentas: CadastroDeFerramentas? = nil) {
        conversa = ModeloDaConversa(endereco: endereco, configuracao: configuracao, ferramentas: ferramentas, temTela: false)
        destinos = ModeloDeDestinos(endereco: endereco, configuracao: configuracao)
    }

    func encerrar() {
        alvos = [:]
        conversa.encerrar()
        destinos.encerrar()
    }

    func atender(_ pedido: PedidoDoWatch) async -> RespostaAoWatch {
        switch pedido {
        case .perguntar(let texto): await perguntar(texto)
        case .enviar(let id): await enviar(id)
        }
    }

    private func perguntar(_ texto: String) async -> RespostaAoWatch {
        guard !conversa.pensando else { return .falha("Ainda estou respondendo a pergunta anterior.") }
        alvos = [:]
        await conversa.perguntar(texto)
        guard let fala = conversa.falas.last else { return .falha("Não entendi a pergunta.") }
        switch fala.resultado {
        case .esperando: return .falha("O Bino não respondeu.")
        case .problema(let p): return .falha(p)
        case .local(let r):
            if r.rascunho != nil { return .init(texto: "Para criar e salvar, peça ao Bino no iPhone.") }
            return await completar(.init(texto: r.faltaConectar ? "\(r.texto) Faça isso no iPhone." : r.texto, falhou: r.falhou, podeErrar: r.ia), com: fala)
        case .veio(let r):
            return await completar(.init(texto: r.resposta.isEmpty ? "Pronto." : r.resposta, podeErrar: r.podeErrar), com: fala)
        }
    }

    private func completar(_ inicial: RespostaAoWatch, com fala: ModeloDaConversa.Fala) async -> RespostaAoWatch {
        var resposta = inicial
        if let aviso = fala.aviso { resposta.texto += "\n\(aviso)" }
        switch fala.acao {
        case .comando(_, let nome): resposta.opcoes = [oferecer(.comando(fala.id), nome: nome)]
        case .favorito(let f, let modo): resposta.opcoes = [oferecer(.destino(.favorito(f), modo), nome: f.nome)]
        case .destino(let busca, let modo):
            await destinos.buscar(busca)
            if let problema = destinos.problema { return .falha(problema) }
            let lugares = destinos.resultados ?? []
            if lugares.isEmpty { return .falha("Não achei \"\(busca)\".") }
            resposta.opcoes = lugares.map { oferecer(.destino(.lugar($0), modo), nome: $0.nome, info: $0.info) }
        case .abastecimento, .abrirTela, .email: resposta.texto += "\nContinue no Bino do iPhone."
        case nil: break
        }
        return resposta
    }

    private func oferecer(_ alvo: Alvo, nome: String, info: String? = nil) -> RespostaAoWatch.Opcao {
        let id = UUID().uuidString
        alvos[id] = alvo
        return .init(id: id, nome: nome, info: info)
    }

    private func enviar(_ id: String) async -> RespostaAoWatch {
        switch alvos[id] {
        case nil: return .falha("Isso já não vale mais. Pergunte de novo.")
        case .destino(let alvo, let modo):
            if await destinos.enviar(alvo, modo: modo) { return .init(texto: "Enviado. Falta confirmar no carro.") }
            return .falha(destinos.problema ?? "Não consegui enviar agora.")
        case .comando(let fala):
            // Responde assim que o servidor recebe: o iPhone pode dormir antes de alguém tocar no carro.
            Task { await conversa.enviarComando(da: fala) }
            for _ in 0..<300 {
                try? await Task.sleep(for: .milliseconds(100))
                switch conversa.falas.first(where: { $0.id == fala })?.comando {
                case .parado, .enviando: continue
                case .aguardando: return .init(texto: "Enviado. Falta tocar em Fazer no carro.")
                case .terminou(let estado): return .init(texto: estado.texto, falhou: estado != .feito)
                case .problema(let p): return .falha(p)
                case nil: return .falha("A conexão com o carro mudou.")
                }
            }
            return .falha("Não consegui enviar agora.")
        }
    }
}
