import Foundation
import Observation

@MainActor @Observable
final class ModeloDoInicio {
    enum Modo: Equatable { case exemplo, ligado, cofreFechado }

    private(set) var modo = Modo.exemplo
    private(set) var estado: EstadoDoCarro?
    private(set) var erro: ErroDoPainel?

    @ObservationIgnored private let cofre: any CofreDoEndereco
    @ObservationIgnored private let arquivo: ArquivoDaUltimaLeitura
    @ObservationIgnored private let configuracao: URLSessionConfiguration
    @ObservationIgnored private let watch: EnvioAoWatch?
    @ObservationIgnored private var leitor: any LeitorDoCarro = LeitorDeExemplo()
    @ObservationIgnored private var emAndamento: Task<Void, Never>?
    /// Muda ao ligar ou desligar: resposta de uma conexão antiga é descartada.
    @ObservationIgnored private var geracao = 0

    init(
        cofre: any CofreDoEndereco = CofreNoKeychain(),
        arquivo: ArquivoDaUltimaLeitura = .padrao,
        configuracao: URLSessionConfiguration = ClienteDoPainel.configuracaoPadrao,
        watch: EnvioAoWatch? = nil
    ) {
        self.cofre = cofre
        self.arquivo = arquivo
        self.configuracao = configuracao
        self.watch = watch
        watch?.ativar()
        abrirCofre()
    }

    private func abrirCofre() {
        do {
            if let endereco = try cofre.ler() { usar(endereco) } else { modo = .exemplo }
        } catch {
            // Pode haver endereço salvo: não é seguro mostrar o exemplo.
            modo = .cofreFechado
            erro = .cofre
        }
    }

    private func usar(_ endereco: EnderecoDoPainel) {
        trocarLeitor(LeitorDoServidor(cliente: ClienteDoPainel(endereco: endereco, configuracao: configuracao), arquivo: arquivo))
        modo = .ligado
    }

    private func trocarLeitor(_ novo: any LeitorDoCarro) {
        geracao += 1
        emAndamento?.cancel()
        emAndamento = nil
        leitor = novo
        estado = nil
        erro = nil
    }

    /// Chamadas ao mesmo tempo esperam a mesma leitura.
    func atualizar(completo: Bool = false) async {
        if modo == .cofreFechado { abrirCofre() }
        guard modo != .cofreFechado else { return }
        if let emAndamento { return await emAndamento.value }
        let minha = geracao, leitor = leitor
        let tarefa = Task {
            if estado == nil, let guardado = await leitor.ultimoConhecido(), minha == geracao { estado = guardado }
            do {
                let novo = try await leitor.lerEstado(completo: completo)
                guard minha == geracao else { return }
                estado = novo
                erro = nil
                if modo == .ligado { watch?.enviar(novo.resumoParaWatch) }
            } catch {
                guard minha == geracao, !(error is CancellationError) else { return }
                self.erro = error as? ErroDoPainel ?? .foraDoAr
            }
        }
        emAndamento = tarefa
        await tarefa.value
        if minha == geracao { emAndamento = nil }
    }

    /// Só salva depois que o painel responde.
    func ligar(texto: String) async throws {
        let endereco = try EnderecoDoPainel(texto: texto)
        let teste = ClienteDoPainel(endereco: endereco, configuracao: configuracao)
        defer { teste.encerrar() }
        _ = try await teste.ler(.ultima, como: Resposta.Ultima.self)
        try Task.checkCancellation()
        try cofre.salvar(endereco)
        await (leitor as? LeitorDoServidor)?.encerrar()
        arquivo.apagar()
        usar(endereco)
        watch?.desconectar()
        await atualizar(completo: true)
    }

    func desligar() async throws {
        try cofre.apagar()
        await (leitor as? LeitorDoServidor)?.encerrar()
        arquivo.apagar()
        trocarLeitor(LeitorDeExemplo())
        modo = .exemplo
        watch?.desconectar()
        await atualizar()
    }
}
