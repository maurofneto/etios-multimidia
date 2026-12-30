import Foundation
import Observation

/// Busca um lugar e manda para a central, que só mostra: quem inicia a rota é quem está no carro.
@MainActor @Observable
final class ModeloDeDestinos {
    private(set) var dados: Destinos?
    private(set) var erro: ErroDoPainel?
    /// Nulo antes da primeira busca.
    private(set) var resultados: [Lugar]?
    private(set) var buscando = false
    private(set) var enviando = false
    var problema: String?

    @ObservationIgnored private let cliente: ClienteDoPainel
    @ObservationIgnored private let envio: EnvioAoPainel
    @ObservationIgnored private var encerrado = false
    /// Leitura pedida antes de um envio não pode apagar o estado dele.
    @ObservationIgnored private var envios = 0
    /// Guardado quando não se sabe se chegou: a nova tentativa repete o mesmo pedido.
    @ObservationIgnored private var incerto: (alvo: AlvoDoDestino, pedido: PedidoDeDestino)?

    init(endereco: EnderecoDoPainel, configuracao: URLSessionConfiguration) {
        cliente = ClienteDoPainel(endereco: endereco, configuracao: configuracao)
        envio = EnvioAoPainel(endereco: endereco, configuracao: configuracao)
    }

    var semRota: Bool { dados == nil && erro == .recusado }
    var semPermissao: Bool { dados != nil && dados?.pode_enviar != true }

    func atualizar() async {
        let antes = envios
        do {
            let novo = try await cliente.ler(.destinos, como: Destinos.self)
            guard !encerrado, antes == envios else { return }
            dados = novo
            erro = nil
        } catch {
            guard !encerrado, !(error is CancellationError) else { return }
            self.erro = error as? ErroDoPainel ?? .foraDoAr
        }
    }

    func limparBusca() {
        resultados = nil
        problema = nil
    }

    /// Só quando a pessoa pede: o servidor limita as buscas por hora.
    func buscar(_ texto: String) async {
        let limpo = String(texto.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Lugar.limiteDaBusca))
        guard !limpo.isEmpty, !buscando else { return }
        buscando = true
        limparBusca()
        defer { buscando = false }
        do {
            let r = try await cliente.ler(.busca, busca: limpo, como: ResultadoDaBusca.self)
            guard !encerrado else { return }
            resultados = r.itens.lugares
        } catch {
            guard !encerrado, !(error is CancellationError) else { return }
            if error as? ErroDoPainel == .recusado { Task { await self.atualizar() } }
            problema = (error as? ErroDoPainel ?? .foraDoAr).mensagemDaBusca
        }
    }

    /// Verdadeiro quando o servidor confirmou.
    func enviar(_ alvo: AlvoDoDestino, modo: ModoDaRota? = nil) async -> Bool {
        guard !enviando, !encerrado else { return false }
        enviando = true
        envios += 1
        problema = nil
        defer { enviando = false }
        let pedido = incerto?.alvo == alvo && incerto?.pedido.modo == modo ? incerto!.pedido : PedidoDeDestino(alvo, modo: modo)
        incerto = (alvo, pedido)
        // Tarefa própria: fechar a tela não cancela o envio.
        let resultado = await Task { [envio] () -> Result<EnvioDeDestino, ErroDoEnvio> in
            do {
                return .success(try await envio.enviar(pedido, para: .destinos, como: DestinoRecebido.self).envio)
            } catch {
                return .failure(error as? ErroDoEnvio ?? .semResposta(.foraDoAr))
            }
        }.value
        envios += 1
        guard !encerrado else { return false }
        switch resultado {
        case .success(let novo):
            incerto = nil
            if dados == nil { dados = Destinos(pode_enviar: true) }
            dados?.envio = novo
            return true
        case .failure(let erro):
            if case .semResposta = erro {} else { incerto = nil }
            if erro == .semPermissao { dados?.pode_enviar = false }
            problema = erro.mensagemDoDestino
            return false
        }
    }

    func encerrar() {
        encerrado = true
        cliente.encerrar()
        envio.encerrar()
    }
}
