import Foundation
import Observation

/// Conversa com o Bino. Fica só na memória e acaba quando o app fecha ou a conexão muda.
@MainActor @Observable
final class ModeloDaConversa {
    enum EnvioDeComando: Equatable { case parado, enviando, aguardando, terminou(ComandoEnviado.Estado), problema(String) }

    enum Salvamento: Equatable { case parado, salvando, salvo, problema(String) }

    struct Fala: Identifiable, Equatable {
        enum Resultado: Equatable { case esperando, veio(RespostaDoBino), local(RespostaLocal), problema(String) }

        let id = UUID()
        var pergunta: String
        /// Pergunta falada tem resposta falada.
        var falada = false
        /// Só na memória e só até o servidor responder.
        var audio: Data?
        var resultado = Resultado.esperando
        var comando = EnvioDeComando.parado
        var salvamento = Salvamento.parado
        /// O que a IA está fazendo agora, como "Vendo sua agenda".
        var andamento: String?
        /// Por que a resposta veio sem a IA.
        var aviso: String?
        /// Um serviço de fora espera o toque da pessoa.
        var confirmacao: PedidoDeServico?

        var acao: AcaoDoBino? {
            switch resultado {
            case .veio(let r): r.acao
            case .local(let r): r.acao
            case .esperando, .problema: nil
            }
        }
    }

    private(set) var situacao: SituacaoDoBino?
    private(set) var erro: ErroDoPainel?
    private(set) var falas: [Fala] = []

    @ObservationIgnored private let cliente: ClienteDoPainel
    @ObservationIgnored private let envio: EnvioAoPainel
    @ObservationIgnored private let comandos: ClienteDeComandos
    @ObservationIgnored private let consulta: Duration
    @ObservationIgnored private let ferramentas: CadastroDeFerramentas?
    @ObservationIgnored private let ia: ConversaComIA?
    /// Guardado quando não se sabe se chegou: a nova tentativa repete o mesmo pedido.
    @ObservationIgnored private var incertos: [Fala.ID: PedidoDeComando] = [:]
    @ObservationIgnored private var encerrado = false
    @ObservationIgnored private let temTela: Bool
    @ObservationIgnored private var espera: CheckedContinuation<RespostaDoCartao, Never>?

    init(endereco: EnderecoDoPainel, configuracao: URLSessionConfiguration, consulta: Duration = .seconds(2), ferramentas: CadastroDeFerramentas? = nil, temTela: Bool = true) {
        self.temTela = temTela
        self.ferramentas = ferramentas
        self.consulta = consulta
        cliente = ClienteDoPainel(endereco: endereco, configuracao: configuracao)
        comandos = ClienteDeComandos(endereco: endereco, configuracao: configuracao)
        // A IA parada leva uns 12 s para acordar e mais um tempo para responder.
        let paciente = configuracao.copy() as! URLSessionConfiguration
        paciente.timeoutIntervalForRequest = 60
        paciente.timeoutIntervalForResource = 75
        let envio = EnvioAoPainel(endereco: endereco, configuracao: paciente)
        self.envio = envio
        ferramentas?.canal.envio = envio
        ia = ferramentas.map { ConversaComIA(envio: envio, ferramentas: $0) }
    }

    var semRota: Bool { situacao == nil && erro == .recusado }
    var comIA: Bool { situacao?.iaComFerramentas?.disponivel == true }
    var podePerguntar: Bool { situacao?.pode_perguntar == true || comIA }
    var semPermissao: Bool { situacao != nil && !podePerguntar }
    var pensando: Bool { falas.last?.resultado == .esperando }
    var acordando: Bool { pensando && situacao?.dormindo == true }

    func atualizar() async {
        do {
            let nova = try await cliente.ler(.bino, como: SituacaoDoBino.self)
            guard !encerrado else { return }
            situacao = nova
            erro = nil
        } catch {
            guard !encerrado, !(error is CancellationError) else { return }
            self.erro = error as? ErroDoPainel ?? .foraDoAr
        }
    }

    /// Devolve a ação para a tela abrir. Uma pergunta por vez.
    @discardableResult
    func perguntar(_ texto: String, falada: Bool = false) async -> AcaoDoBino? {
        let limpo = String(texto.trimmingCharacters(in: .whitespacesAndNewlines).prefix(PerguntaAoBino.limite))
        guard !limpo.isEmpty, !pensando, !encerrado else { return nil }
        return await perguntar(Fala(pergunta: limpo, falada: falada))
    }

    @discardableResult
    func perguntar(audio: Data) async -> AcaoDoBino? {
        guard !pensando, !encerrado else { return nil }
        return await perguntar(Fala(pergunta: "Pergunta falada", falada: true, audio: audio))
    }

    private func perguntar(_ fala: Fala) async -> AcaoDoBino? {
        falas.append(fala)
        // A IA dorme quando fica parada: confere se vai precisar acordar.
        Task { await self.atualizar() }
        // Tarefa própria: fechar a tela não perde a resposta.
        return await Task { await self.responder(fala) }.value
    }

    func perguntarDeNovo(_ fala: Fala) async -> AcaoDoBino? {
        guard !pensando else { return nil }
        falas.removeAll { $0.id == fala.id }
        return await perguntar(Fala(pergunta: fala.pergunta, falada: fala.falada, audio: fala.audio))
    }

    private func responder(_ fala: Fala) async -> AcaoDoBino? {
        // O Watch pergunta sem ter aberto a conversa antes.
        if situacao == nil { await atualizar() }
        if fala.audio == nil, let feito = await responderComIA(fala, fala.pergunta) { return feito.acao }
        // Sem a IA, as ferramentas do iPhone vêm antes: agenda, listas e clima não passam pelo servidor.
        if fala.audio == nil, let local = await ferramentas?.responder(fala.pergunta) {
            if let i = falas.firstIndex(where: { $0.id == fala.id }) { falas[i].resultado = .local(local) }
            return nil
        }
        var resultado: Fala.Resultado
        do {
            let r = if let audio = fala.audio {
                try await envio.enviar(audio: audio, para: .pergunta, como: RespostaDoBino.self)
            } else {
                try await envio.enviar(PerguntaAoBino(texto: fala.pergunta), para: .pergunta, como: RespostaDoBino.self)
            }
            resultado = r.erro.map { .problema($0) } ?? .veio(r)
            if r.fonte == "ia" { situacao?.ia_pronta = true }
        } catch {
            let erro = error as? ErroDoEnvio ?? .semResposta(.foraDoAr)
            if erro == .semPermissao { situacao?.pode_perguntar = false }
            resultado = .problema(erro.mensagemDaConversa)
        }
        if fala.audio != nil, case .veio(let r) = resultado, let ouvido = r.texto, let feito = await responderComIA(fala, ouvido) { return feito.acao }
        // Pergunta gravada só vira texto no servidor: com o texto, as ferramentas do iPhone têm a vez.
        if fala.audio != nil, case .veio(let r) = resultado, let ouvido = r.texto, let local = await ferramentas?.responder(ouvido) {
            if let i = falas.firstIndex(where: { $0.id == fala.id }) {
                (falas[i].pergunta, falas[i].audio, falas[i].resultado) = (ouvido, nil, .local(local))
            }
            return nil
        }
        guard !encerrado, let i = falas.firstIndex(where: { $0.id == fala.id }) else { return nil }
        falas[i].resultado = resultado
        if case .veio(let r) = resultado {
            falas[i].audio = nil
            if fala.audio != nil, let ouvido = r.texto { falas[i].pergunta = ouvido }
        }
        if case .veio(let r) = resultado { return r.acao }
        return nil
    }

    /// Nulo: sem IA para esta pergunta, segue pelas regras. A ação volta só quando a tela pode abrir sozinha.
    private func responderComIA(_ fala: Fala, _ pergunta: String) async -> (acao: AcaoDoBino?, Void)? {
        guard let ia, let ferramentas, let situacaoDaIA = situacao?.iaComFerramentas else { return nil }
        guard situacaoDaIA.disponivel else {
            mudar(fala.id) { $0.aviso = situacaoDaIA.aviso }
            return nil
        }
        let resposta: RespostaLocal
        if let local = await ferramentas.responderSemIA(pergunta) {
            // Localização do carro, ferramenta desligada ou sem aceite: a pergunta nem vai para a IA.
            resposta = local
        } else {
            do {
                resposta = try await ia.perguntar(pergunta, andamento: { texto in mudar(fala.id) { $0.andamento = texto } }, confirmar: { await confirmar($0, da: fala.id) })
            } catch {
                let nova = SituacaoDaIA(error)
                if nova.motivo != "fora_do_ar" { situacao?.iaComFerramentas = nova }
                mudar(fala.id) { ($0.andamento, $0.aviso) = (nil, nova.aviso) }
                return nil
            }
        }
        mudar(fala.id) { ($0.pergunta, $0.audio, $0.andamento, $0.aviso, $0.resultado) = (pergunta, nil, nil, resposta.aviso, .local(resposta)) }
        // Depois de ler texto de fora, a tela só abre com o toque da pessoa.
        return (resposta.ia && !ia.leuConteudoExterno ? resposta.acao : nil, ())
    }

    /// Fica esperando até a pessoa tocar ou a conversa acabar.
    private func confirmar(_ pedido: PedidoDeServico, da id: Fala.ID) async -> RespostaDoCartao {
        guard temTela else { return .semTela }
        guard !encerrado, espera == nil else { return .nao }
        mudar(id) { $0.confirmacao = pedido }
        let r = await withCheckedContinuation { espera = $0 }
        mudar(id) { $0.confirmacao = nil }
        return r
    }

    /// Chamado só pelo toque da pessoa no cartão.
    func responderCartao(_ resposta: RespostaDoCartao) {
        espera?.resume(returning: resposta)
        espera = nil
    }

    private func mudar(_ id: Fala.ID, _ mudanca: (inout Fala) -> Void) {
        guard !encerrado, let i = falas.firstIndex(where: { $0.id == id }) else { return }
        mudanca(&falas[i])
    }

    /// Chamado só pelo toque em "Salvar", com o que a pessoa conferiu.
    func salvar(_ rascunho: RascunhoDaFerramenta, da id: Fala.ID) async {
        guard let ferramentas, let i = falas.firstIndex(where: { $0.id == id }), case .local(let r) = falas[i].resultado, r.rascunho != nil,
              falas[i].salvamento != .salvando, falas[i].salvamento != .salvo
        else { return }
        falas[i].salvamento = .salvando
        var fim = Salvamento.salvo
        do { try await ferramentas.salvar(rascunho, em: r.donaDoRascunho ?? r.ferramenta) } catch {
            fim = .problema((error as? FalhaDaFerramenta)?.mensagem ?? "Não consegui salvar. Tente de novo.")
        }
        if let i = falas.firstIndex(where: { $0.id == id }) { falas[i].salvamento = fim }
    }

    /// Chamado só pelo toque da pessoa. Acompanha até a central responder ou o comando vencer.
    func enviarComando(da id: Fala.ID) async {
        guard let fala = falas.first(where: { $0.id == id }), case .comando(let cmd, _) = fala.acao,
              fala.comando != .enviando, fala.comando != .aguardando
        else { return }
        marcar(id, .enviando)
        // Tarefa própria: fechar a tela não cancela o envio nem o acompanhamento.
        await Task {
            let pedido = incertos[id] ?? PedidoDeComando(cmd: cmd)
            do {
                let enviado = try await comandos.enviar(pedido)
                incertos[id] = nil
                await acompanhar(enviado, da: id)
            } catch {
                let erro = error as? ErroDoEnvio ?? .semResposta(.foraDoAr)
                if case .semResposta = erro { incertos[id] = pedido } else { incertos[id] = nil }
                marcar(id, .problema(erro.mensagemDoComando))
            }
        }.value
    }

    /// O comando vale 30 s no servidor. Depois de 20 consultas sem resposta final, conta como vencido.
    private func acompanhar(_ enviado: ComandoEnviado, da id: Fala.ID) async {
        var estado = enviado.estado
        marcar(id, estado == .aguardando ? .aguardando : .terminou(estado))
        for _ in 0..<20 where estado == .aguardando && !encerrado {
            try? await Task.sleep(for: consulta)
            estado = await comandos.estado(de: enviado.id) ?? estado
        }
        marcar(id, .terminou(estado == .aguardando ? .vencido : estado))
    }

    private func marcar(_ id: Fala.ID, _ novo: EnvioDeComando) {
        guard !encerrado, let i = falas.firstIndex(where: { $0.id == id }) else { return }
        falas[i].comando = novo
    }

    func encerrar() {
        encerrado = true
        responderCartao(.nao)
        falas = []
        ia?.recomecar()
        ferramentas?.canal.envio = nil
        cliente.encerrar()
        envio.encerrar()
        comandos.encerrar()
    }
}
