import Foundation
import Observation

@MainActor @Observable
final class ModeloDoInicio {
    enum Modo: Equatable { case exemplo, ligado, cofreFechado }

    private(set) var modo = Modo.exemplo
    private(set) var estado: EstadoDoCarro?
    private(set) var erro: ErroDoPainel?
    private var andouEm: Date?
    /// Trocando ou testando um endereço. Só uma ligação por vez, para o código não ser gasto duas vezes.
    private(set) var ligando = false
    /// Há um endereço recebido por código que ainda não passou no teste.
    private(set) var temPendente = false
    private(set) var nomeDoCarro: String?
    /// Nulo até o painel responder, ou se ele ainda não separa os dados por perfil.
    private(set) var perfil: Perfil?
    /// O painel manda só os dados do perfil deste iPhone: os textos podem dizer "seu" e "suas".
    private(set) var soMeus = false
    private(set) var abastecimentos = ModeloDeAbastecimentos(exemplo: .exemplo())
    /// Nulos no exemplo: dependem do painel.
    private(set) var conversa: ModeloDaConversa?
    private(set) var destinos: ModeloDeDestinos?
    private(set) var direcao: ModeloDaDirecao?
    private(set) var comandos: ModeloDeComandos?
    private(set) var agora: ModeloDoAgora?
    let compromisso: ModeloDoCompromisso
    let ferramentas: CadastroDeFerramentas
    /// Servidor que veio na configuração do app. Sem ele, só o QR Code conecta.
    let servidorDeFabrica: String?

    @ObservationIgnored private let cofre: any CofreDoEndereco
    @ObservationIgnored private let cofrePendente: any CofreDoEndereco
    @ObservationIgnored private let preferencias: UserDefaults
    @ObservationIgnored private let arquivo: ArquivoDaUltimaLeitura
    @ObservationIgnored private let configuracao: URLSessionConfiguration
    @ObservationIgnored private let watch: EnvioAoWatch?
    @ObservationIgnored private var ponte: PonteDoWatch?
    @ObservationIgnored private var endereco: EnderecoDoPainel?
    @ObservationIgnored private var leitor: any LeitorDoCarro = LeitorDeExemplo()
    @ObservationIgnored private var emAndamento: Task<Void, Never>?
    /// Muda ao ligar ou desligar: resposta de uma conexão antiga é descartada.
    @ObservationIgnored private var geracao = 0

    init(
        cofre: any CofreDoEndereco = CofreNoKeychain(),
        cofrePendente: any CofreDoEndereco = CofreNoKeychain.pendente,
        preferencias: UserDefaults = .standard,
        arquivo: ArquivoDaUltimaLeitura = .padrao,
        configuracao: URLSessionConfiguration = ClienteDoPainel.configuracaoPadrao,
        servidorDeFabrica: String? = Bundle.main.object(forInfoDictionaryKey: "ServidorDoPainel") as? String,
        watch: EnvioAoWatch? = nil
    ) {
        self.cofre = cofre
        self.cofrePendente = cofrePendente
        self.preferencias = preferencias
        let ferramentas = CadastroDeFerramentas.padrao(preferencias: preferencias)
        self.ferramentas = ferramentas
        compromisso = ModeloDoCompromisso(agenda: { ferramentas.agendaLigada })
        nomeDoCarro = preferencias.string(forKey: Self.chaveDoNome)
        self.servidorDeFabrica = servidorDeFabrica.flatMap { try? ConviteDeLigacao(servidor: $0, codigo: "000000").servidor }
        self.arquivo = arquivo
        self.configuracao = configuracao
        self.watch = watch
        watch?.atender = { [weak self] in await self?.atender($0) ?? .falha("Abra o Bino no iPhone.") }
        abrirCofre()
        watch?.ativar()
        temPendente = (try? cofrePendente.ler()) != nil
    }

    private static let chaveDoNome = "nomeDoCarro"
    /// Um por servidor, como a fila de abastecimentos. Guarda só o id do perfil.
    private static func chaveDoPerfil(_ endereco: EnderecoDoPainel) -> String { "perfil-" + ArquivoDosGuardados.marca(de: endereco) }

    private func abrirCofre() {
        do {
            if let endereco = try cofre.ler() { usar(endereco) } else { modo = .exemplo }
        } catch {
            // Pode haver endereço salvo: não é seguro mostrar o exemplo.
            modo = .cofreFechado
            erro = .cofre
        }
    }

    /// Pergunta ou envio que veio do Watch.
    func atender(_ pedido: PedidoDoWatch) async -> RespostaAoWatch {
        if modo == .cofreFechado { abrirCofre() }
        guard let ponte else {
            return .falha(modo == .cofreFechado ? "Desbloqueie o iPhone e tente de novo." : "Conecte o iPhone ao carro primeiro.")
        }
        return await ponte.atender(pedido)
    }

    private func usar(_ endereco: EnderecoDoPainel) {
        self.endereco = endereco
        perfil = nil
        soMeus = preferencias.string(forKey: Self.chaveDoPerfil(endereco)) != nil
        trocarLeitor(LeitorDoServidor(cliente: ClienteDoPainel(endereco: endereco, configuracao: configuracao), arquivo: arquivo))
        abastecimentos = ModeloDeAbastecimentos(
            endereco: endereco, configuracao: configuracao, arquivo: ArquivoDosGuardados(ao: arquivo, de: endereco)
        )
        conversa = ModeloDaConversa(endereco: endereco, configuracao: configuracao, ferramentas: ferramentas)
        destinos = ModeloDeDestinos(endereco: endereco, configuracao: configuracao)
        direcao = ModeloDaDirecao(endereco: endereco, configuracao: configuracao)
        comandos = ModeloDeComandos(endereco: endereco, configuracao: configuracao)
        agora = ModeloDoAgora(endereco: endereco, configuracao: configuracao)
        ferramentas.agendaNoCarro?.usar(endereco, configuracao: configuracao)
        ponte = PonteDoWatch(endereco: endereco, configuracao: configuracao, ferramentas: ferramentas)
        modo = .ligado
    }

    private func trocarLeitor(_ novo: any LeitorDoCarro) {
        geracao += 1
        emAndamento?.cancel()
        emAndamento = nil
        leitor = novo
        estado = nil
        andouEm = nil
        erro = nil
    }

    /// Chamadas ao mesmo tempo esperam a mesma leitura.
    func atualizar(completo: Bool = false) async {
        if modo == .cofreFechado { abrirCofre() }
        guard modo != .cofreFechado else { return }
        if let emAndamento { return await emAndamento.value }
        let minha = geracao, leitor = leitor
        var trocou = false
        let tarefa = Task {
            if estado == nil, let guardado = await leitor.ultimoConhecido(), minha == geracao { estado = guardado }
            do {
                // Antes dos dados: o que é de um perfil não pode se misturar com o que é de outro.
                if try await conferirPerfil(minha) { return trocou = true }
                guard minha == geracao else { return }
                let novo = try await leitor.lerEstado(completo: completo)
                guard minha == geracao else { return }
                estado = novo
                andouEm = novo.andouEm ?? andouEm
                erro = nil
                enviarAoWatch()
            } catch {
                guard minha == geracao, !(error is CancellationError) else { return }
                self.erro = error as? ErroDoPainel ?? .foraDoAr
            }
        }
        emAndamento = tarefa
        await tarefa.value
        if trocou { return await atualizar(completo: true) }
        if minha == geracao { emAndamento = nil }
        if minha == geracao, erro == nil {
            Task { [abastecimentos] in await abastecimentos.enviarOQueFalta() }
            if modo == .ligado { Task { [ferramentas] in await ferramentas.agendaNoCarro?.sincronizar(forcar: completo) } }
        }
    }

    /// Só o movimento conta: com o carro parado, a rota pode continuar aberta na central.
    /// A folga de um minuto cobre o semáforo.
    func naEstrada(em agora: Date) -> Bool { andouEm.map { agora.timeIntervalSince($0) < 60 } ?? false }

    /// O que muda depressa: rota, música e o caminho até o compromisso.
    func atualizarAgora() async {
        guard modo == .ligado else { return }
        async let doCarro: Void? = agora?.atualizar()
        async let daAgenda: Void = compromisso.atualizar(carro: estado?.localizacao)
        _ = await (doCarro, daAgenda)
    }

    /// Verdadeiro se o acesso passou a outro perfil, com tudo o que era do anterior já apagado.
    private func conferirPerfil(_ minha: Int) async throws -> Bool {
        guard modo == .ligado, let endereco else { return false }
        let cliente = ClienteDoPainel(endereco: endereco, configuracao: configuracao)
        defer { cliente.encerrar() }
        let novo: Perfil
        do {
            novo = try await cliente.ler(.eu, como: Perfil.self)
        } catch ErroDoPainel.recusado {
            // Painel sem esta rota: segue como antes. Um acesso cancelado aparece na leitura seguinte.
            if minha == geracao { (perfil, soMeus) = (nil, false) }
            return false
        }
        guard minha == geracao, let id = novo.perfil_id, !id.isEmpty else { return false }
        let chave = Self.chaveDoPerfil(endereco), anterior = preferencias.string(forKey: chave)
        let trocou = anterior != nil && anterior != id
        let antigo = leitor as? LeitorDoServidor
        if trocou {
            abastecimentos.encerrar(apagando: true)
            encerrarConversa()
            arquivo.apagar()
            watch?.desconectar()
            // O acesso já é do outro perfil: não dá mais para apagar a lista do anterior.
            ferramentas.agendaNoCarro?.esquecer(apagando: false)
            usar(endereco)
        }
        // Só depois de apagar: se o app fechar antes, a limpeza recomeça na próxima leitura.
        preferencias.set(id, forKey: chave)
        (perfil, soMeus) = (novo, true)
        if trocou { await antigo?.encerrar() }
        return trocou
    }

    /// Endereço completo, sem código: nenhuma tela pede isso, só os testes usam. Só salva depois que o painel responde.
    func ligar(texto: String) async throws {
        let endereco = try EnderecoDoPainel(texto: texto)
        try await umaPorVez {
            try await self.testar(endereco)
            try await self.ativar(endereco)
        }
    }

    /// Código lido do QR ou digitado. O servidor gasta o código ao responder, então o token é guardado antes do teste.
    func ligar(convite: ConviteDeLigacao) async throws {
        try await umaPorVez {
            let endereco = try await TrocaDoCodigo(configuracao: self.configuracao).trocar(convite)
            try self.cofrePendente.salvar(endereco)
            self.temPendente = true
            try await self.usarPendente(endereco)
        }
    }

    /// Código digitado: o servidor é o de fábrica.
    func ligar(codigo: String) async throws {
        try await ligar(convite: ConviteDeLigacao(servidor: servidorDeFabrica ?? "", codigo: codigo))
    }

    /// O nome fica neste iPhone e no Watch. Vazio volta a não ter nome.
    func darNome(_ texto: String) {
        let limpo = String(texto.trimmingCharacters(in: .whitespacesAndNewlines).prefix(30))
        nomeDoCarro = limpo.isEmpty ? nil : limpo
        preferencias.set(nomeDoCarro, forKey: Self.chaveDoNome)
        enviarAoWatch()
    }

    private func enviarAoWatch() {
        guard modo == .ligado, var resumo = estado?.resumoParaWatch else { return }
        resumo.nome = nomeDoCarro
        resumo.perfil = endereco.flatMap { preferencias.string(forKey: Self.chaveDoPerfil($0)) }
        watch?.enviar(resumo)
    }

    func testarPendente() async throws {
        try await umaPorVez {
            guard let endereco = try self.cofrePendente.ler() else { return self.temPendente = false }
            try await self.usarPendente(endereco)
        }
    }

    /// Roda até o fim mesmo se a tela fechar: parar no meio perderia o token de um código já gasto.
    private func umaPorVez(_ acao: @escaping @MainActor () async throws -> Void) async throws {
        guard !ligando else { throw CancellationError() }
        ligando = true
        defer { ligando = false }
        try await Task { try await acao() }.value
    }

    private func usarPendente(_ endereco: EnderecoDoPainel) async throws {
        do {
            try await testar(endereco)
        } catch let erro as ErroDoPainel {
            switch erro {
            case .recusado, .respostaInvalida:
                apagarPendente()
                throw erro
            case .semInternet, .foraDoAr, .conexaoInsegura, .cofre, .muitos:
                // Sem outro endereço em uso não há o que preservar: fica com o novo.
                if modo == .exemplo { try await ativar(endereco) }
                throw ErroDaLigacao.guardadoSemTeste(erro)
            }
        }
        try await ativar(endereco)
    }

    private func testar(_ endereco: EnderecoDoPainel) async throws {
        let teste = ClienteDoPainel(endereco: endereco, configuracao: configuracao)
        defer { teste.encerrar() }
        _ = try await teste.ler(.ultima, como: Resposta.Ultima.self)
    }

    private func ativar(_ endereco: EnderecoDoPainel) async throws {
        try cofre.salvar(endereco)
        apagarPendente()
        abastecimentos.encerrar()
        encerrarConversa()
        await (leitor as? LeitorDoServidor)?.encerrar()
        arquivo.apagar()
        if self.endereco != nil { ferramentas.agendaNoCarro?.esquecer(apagando: true) }
        usar(endereco)
        watch?.desconectar()
        await atualizar(completo: true)
    }

    private func encerrarConversa() {
        conversa?.encerrar()
        destinos?.encerrar()
        direcao?.encerrar()
        comandos?.encerrar()
        agora?.encerrar()
        ponte?.encerrar()
        (conversa, destinos, direcao, comandos, agora, ponte) = (nil, nil, nil, nil, nil, nil)
    }

    private func apagarPendente() {
        try? cofrePendente.apagar()
        temPendente = (try? cofrePendente.ler()) != nil
    }

    func desligar() async throws {
        guard !ligando else { throw CancellationError() }
        try cofre.apagar()
        try cofrePendente.apagar()
        temPendente = false
        nomeDoCarro = nil
        preferencias.removeObject(forKey: Self.chaveDoNome)
        if let endereco { preferencias.removeObject(forKey: Self.chaveDoPerfil(endereco)) }
        (endereco, perfil, soMeus) = (nil, nil, false)
        abastecimentos.encerrar(apagando: true)
        ferramentas.agendaNoCarro?.esquecer(apagando: true)
        encerrarConversa()
        await (leitor as? LeitorDoServidor)?.encerrar()
        arquivo.apagar()
        trocarLeitor(LeitorDeExemplo())
        abastecimentos = ModeloDeAbastecimentos(exemplo: .exemplo())
        modo = .exemplo
        watch?.desconectar()
        await atualizar()
    }
}
