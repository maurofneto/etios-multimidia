import Foundation
import Observation

/// Lista do servidor e o que ainda falta enviar, de uma conexão só.
@MainActor @Observable
final class ModeloDeAbastecimentos {
    enum Resultado: Equatable { case enviado, guardado }
    enum Falha: Error, Equatable { case registro(ErroDoEnvio), naoGuardou }

    private(set) var dados: Abastecimentos?
    private(set) var erro: ErroDoPainel?
    /// Guardados neste iPhone, do mais antigo para o mais novo.
    private(set) var fila: [AbastecimentoGuardado] = []
    private(set) var enviando = false
    /// Depois de um 429, nada é enviado até esta hora.
    private(set) var esperaAte: Date?

    private static let espera: TimeInterval = 15 * 60
    private struct Guardado: Decodable { let id: String }

    @ObservationIgnored private let cliente: ClienteDoPainel?
    @ObservationIgnored private let registro: EnvioAoPainel?
    @ObservationIgnored private let arquivo: ArquivoDosGuardados?
    @ObservationIgnored private var abriu = false
    @ObservationIgnored private var encerrado = false
    @ObservationIgnored private var emAndamento: Task<Void, Never>?

    init(endereco: EnderecoDoPainel, configuracao: URLSessionConfiguration, arquivo: ArquivoDosGuardados) {
        cliente = ClienteDoPainel(endereco: endereco, configuracao: configuracao)
        registro = EnvioAoPainel(endereco: endereco, configuracao: configuracao)
        self.arquivo = arquivo
        abrir()
    }

    /// Exemplo: dados inventados, sem servidor e sem registrar.
    init(exemplo: Abastecimentos) {
        dados = exemplo
        cliente = nil
        registro = nil
        arquivo = nil
    }

    var exemplo: Bool { cliente == nil }
    /// O servidor pode ainda não ter esta rota. Um acesso cancelado dá a mesma resposta, e o Início é quem avisa.
    var semRota: Bool { dados == nil && erro == .recusado }
    /// O do último abastecimento, para o formulário já vir escolhido.
    var combustivelRecente: EstadoDoCarro.Combustivel? {
        dados?.itens.lazy.compactMap { $0.combustivel.flatMap(EstadoDoCarro.Combustivel.init(chave:)) }.first
    }

    var podeRegistrar: Bool { !exemplo && !semRota && !semPermissao }
    /// Vem desligada no painel. Sem lista ainda não dá para saber, e o registro fica guardado.
    var semPermissao: Bool { !exemplo && dados != nil && dados?.pode_registrar != true }
    func esperando(em agora: Date = .now) -> Bool { esperaAte.map { agora < $0 } ?? false }

    /// Quem já recebeu os dados e só espera o envio não aparece de novo como "Falta informar".
    var faltaInformar: [Abastecimentos.Item] {
        let respondidos = Set(fila.compactMap(\.pedido.completa))
        return (dados?.itens ?? []).filter { $0.faltaInformar && !respondidos.contains($0.id) }
    }

    var informados: [Abastecimentos.Item] { (dados?.itens ?? []).filter { !$0.faltaInformar } }

    private func abrir() {
        guard !abriu, let lida = arquivo?.ler() else { return }
        fila = lida
        abriu = true
    }

    /// Chamadas ao mesmo tempo esperam a mesma leitura.
    func atualizar() async {
        guard !exemplo else { return }
        abrir()
        if let emAndamento { return await emAndamento.value }
        let tarefa = Task {
            await ler()
            // Só depois de o servidor mostrar que tem a rota.
            if erro == nil, await enviarFila() { await ler() }
        }
        emAndamento = tarefa
        await tarefa.value
        emAndamento = nil
    }

    /// O Início chama a cada leitura, mas só vai à rede se houver algo a enviar.
    func enviarOQueFalta() async {
        abrir()
        if !esperando(), fila.contains(where: { $0.recusa == nil }) { await atualizar() }
    }

    private func ler() async {
        guard let cliente else { return }
        do {
            let novo = try await cliente.ler(.abastecimentos, como: Abastecimentos.self)
            guard !encerrado else { return }
            dados = novo
            erro = nil
        } catch {
            guard !encerrado, !(error is CancellationError) else { return }
            self.erro = error as? ErroDoPainel ?? .foraDoAr
        }
    }

    /// Guarda antes de enviar: se o app fechar ou a rede cair no meio, nada se perde.
    func registrar(_ pedido: PedidoDeAbastecimento) async throws(Falha) -> Resultado {
        abrir()
        guard abriu, !encerrado else { throw .naoGuardou }
        do { try guardar(fila + [.init(pedido: pedido)]) } catch { throw .naoGuardou }
        // Tarefa própria: fechar a tela não cancela o envio.
        let resultado = await Task { await self.tentar(pedido) }.value
        switch resultado {
        case nil:
            Task { await self.atualizar() }
            return .enviado
        case .dados?, .semPermissao?:
            // A tela ainda está aberta com o que foi digitado: corrige ali.
            try? guardar(fila.filter { $0.id != pedido.id })
            throw .registro(resultado!)
        case .muitos?, .semAcesso?, .semResposta?, .centralDesligada?:
            return .guardado
        }
    }

    func tentarDeNovo(_ id: String) async {
        marcar(id, recusa: nil)
        await atualizar()
    }

    func apagarGuardado(_ id: String) { try? guardar(fila.filter { $0.id != id }) }

    /// Nulo quando o servidor confirmou.
    private func tentar(_ pedido: PedidoDeAbastecimento) async -> ErroDoEnvio? {
        guard let registro else { return .semAcesso }
        guard !esperando() else { return .muitos }
        enviando = true
        defer { enviando = false }
        do {
            _ = try await registro.enviar(pedido, para: .abastecimentos, como: Guardado.self)
            guard !encerrado else { return nil }
            try? guardar(fila.filter { $0.id != pedido.id })
            return nil
        } catch {
            if error as? ErroDoEnvio == .muitos { esperaAte = .now.addingTimeInterval(Self.espera) }
            return error as? ErroDoEnvio ?? .semResposta(.foraDoAr)
        }
    }

    /// Verdadeiro se algum chegou ao servidor.
    private func enviarFila() async -> Bool {
        var enviou = false
        for item in fila where item.recusa == nil {
            guard !encerrado, fila.contains(where: { $0.id == item.id }) else { continue }
            switch await tentar(item.pedido) {
            case nil: enviou = true
            case .dados(let motivo)?: marcar(item.id, recusa: .dados(motivo))
            case .semPermissao?: marcar(item.id, recusa: .semPermissao)
            case .muitos?, .semAcesso?, .semResposta?, .centralDesligada?: return enviou
            }
        }
        return enviou
    }

    private func marcar(_ id: String, recusa: RecusaDoRegistro?) {
        guard let i = fila.firstIndex(where: { $0.id == id }) else { return }
        var nova = fila
        nova[i].recusa = recusa
        try? guardar(nova)
    }

    private func guardar(_ nova: [AbastecimentoGuardado]) throws {
        guard !encerrado, abriu, let arquivo else { throw CocoaError(.fileWriteUnknown) }
        try arquivo.gravar(nova)
        fila = nova
    }

    /// Depois disso, nenhum envio em andamento mexe no arquivo, que pode já ser de outra conexão.
    func encerrar(apagando: Bool = false) {
        encerrado = true
        cliente?.encerrar()
        registro?.encerrar()
        if apagando { arquivo?.apagar() }
    }
}

extension Abastecimentos {
    /// Valores inventados para o modo de exemplo.
    static func exemplo(agora: Date = .now, calendario: Calendar = .current) -> Abastecimentos {
        func mes(_ n: Int) -> String {
            let c = calendario.dateComponents([.year, .month], from: calendario.date(byAdding: .month, value: -n, to: agora) ?? agora)
            return String(format: "%04d-%02d", c.year ?? 0, c.month ?? 0)
        }
        let t = agora.timeIntervalSince1970
        return Abastecimentos(
            pode_registrar: false,
            itens: [
                .init(id: "e1", t: t - 3 * 86400, fonte: "manual", litros: 30.5, preco_litro: 4.19, total: 127.8, combustivel: "etanol", cheio: false, posto: "Posto Exemplo"),
                .init(id: "e2", t: t - 12 * 86400, fonte: "manual", litros: 40, preco_litro: 4.09, total: 163.6, combustivel: "etanol", cheio: true),
            ],
            meses: [
                .init(mes: mes(0), gasto: 291.4, litros: 70.5, custo_km: 0.52, kml: 8, incompleto: false),
                .init(mes: mes(1), gasto: 402, litros: 97, custo_km: 0.55, kml: 7.6, incompleto: false),
                .init(mes: mes(2), gasto: 356.5, litros: 88, custo_km: 0.51, kml: 8.1, incompleto: false),
            ]
        )
    }
}
