import Foundation

/// Lê o painel do carro. Guarda a última leitura real para mostrar quando a conexão falhar.
actor LeitorDoServidor: LeitorDoCarro {
    private let cliente: ClienteDoPainel
    private let arquivo: ArquivoDaUltimaLeitura
    private var ultimo: EstadoDoCarro?
    private var lentoEm: Date?
    private var encerrado = false

    /// As partes lentas fazem o servidor percorrer o histórico, por isso não vão a cada 30 s.
    private static let intervaloLento: TimeInterval = 120

    init(cliente: ClienteDoPainel, arquivo: ArquivoDaUltimaLeitura = .padrao) {
        self.cliente = cliente
        self.arquivo = arquivo
    }

    func ultimoConhecido() -> EstadoDoCarro? {
        if ultimo == nil { ultimo = arquivo.ler() }
        return ultimo
    }

    /// Depois disso, nenhuma leitura em andamento volta a gravar o arquivo.
    func encerrar() {
        encerrado = true
        cliente.encerrar()
    }

    func lerEstado(completo: Bool) async throws -> EstadoDoCarro {
        var estado = ultimoConhecido() ?? EstadoDoCarro()
        let querLento = completo || estado.incompleto || lentoEm.map { Date.now.timeIntervalSince($0) >= Self.intervaloLento } ?? true

        async let ultima = cliente.ler(.ultima, como: Resposta.Ultima.self)
        async let localizacao = lerLocalizacao()
        async let tanque = parte(.tanque, Resposta.Tanque.self)
        async let consumo = parte(.consumo, Resposta.Consumo.self, se: querLento)
        async let ajustes = parte(.ajustes, Resposta.Ajustes.self, se: querLento)
        async let viagens = parte(.viagens, Resposta.Viagens.self, se: querLento)
        async let manutencao = parte(.manutencao, Resposta.Manutencoes.self, se: querLento)

        // Sem a última leitura não há como dizer a idade do resto: falha tudo.
        estado.aplicar(try await ultima, recebidaEm: .now)

        estado.localizacao = nil
        switch await localizacao {
        case .success(let r): estado.aplicar(r)
        case .failure(let erro): if erro == .recusado { estado.localizacao = .semPermissao }
        }

        let partes = await (tanque, consumo, ajustes, viagens, manutencao)
        if case .veio(let r) = partes.0 { estado.aplicar(r) }
        if case .veio(let r) = partes.1 { estado.aplicar(r) }
        if case .veio(let r) = partes.2 { estado.aplicar(r) }
        if case .veio(let r) = partes.3 { estado.aplicar(r) }
        if case .veio(let r) = partes.4 { estado.aplicar(r) }
        estado.incompleto = partes.0.falhou || partes.1.falhou || partes.2.falhou || partes.3.falhou || partes.4.falhou

        guard !encerrado else { throw CancellationError() }
        try Task.checkCancellation()
        if querLento { lentoEm = .now }
        // O tanque já chegou e a autonomia ainda não: pede tudo na próxima volta, sem esperar 2 min.
        if estado.nivelDoTanque != nil, estado.autonomiaKm == nil { lentoEm = nil }
        ultimo = estado
        arquivo.gravar(estado)
        return estado
    }

    /// Tem permissão própria no painel, por isso não vem da última leitura.
    private func lerLocalizacao() async -> Result<Resposta.Estacionado, ErroDoPainel> {
        do { return .success(try await cliente.ler(.estacionado, como: Resposta.Estacionado.self)) } catch {
            return .failure(error as? ErroDoPainel ?? .foraDoAr)
        }
    }

    private enum Parte<T: Sendable>: Sendable {
        case veio(T), falha, naoPedida
        var falhou: Bool { if case .falha = self { true } else { false } }
    }

    private func parte<T: Decodable & Sendable>(_ rota: RotaDoPainel, _ tipo: T.Type, se pedir: Bool = true) async -> Parte<T> {
        guard pedir else { return .naoPedida }
        do { return .veio(try await cliente.ler(rota, como: tipo)) } catch { return .falha }
    }
}

/// Sem localização, endereço ou token. Fica fora do backup e protegido com o aparelho bloqueado.
struct ArquivoDaUltimaLeitura: Sendable {
    let url: URL

    static var padrao: ArquivoDaUltimaLeitura {
        .init(url: URL.applicationSupportDirectory.appending(path: "ultima-leitura.json"))
    }

    func ler() -> EstadoDoCarro? {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(EstadoDoCarro.self, from: $0) }
    }

    func gravar(_ estado: EstadoDoCarro) {
        guard let dados = try? JSONEncoder().encode(estado) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? dados.write(to: url, options: [.atomic, .completeFileProtection])
        var destino = url
        var valores = URLResourceValues()
        valores.isExcludedFromBackup = true
        try? destino.setResourceValues(valores)
    }

    func apagar() { try? FileManager.default.removeItem(at: url) }
}
