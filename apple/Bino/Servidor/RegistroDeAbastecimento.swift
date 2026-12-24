import CryptoKit
import Foundation

enum ErroDoRegistro: Error, Equatable {
    /// 400, com o motivo que o servidor escreveu.
    case dados(String?)
    /// 403: a permissão é por celular e fica no painel.
    case semPermissao
    /// 404: o painel não conhece mais este iPhone.
    case semAcesso
    /// 429: o servidor limita os registros por hora em cada celular.
    case muitos
    /// Sem saber se o servidor guardou. Repetir o mesmo pedido é seguro.
    case semResposta(ErroDoPainel)
}

/// O único POST com o acesso do carro, sempre na mesma rota.
/// Fica fora do `ClienteDoPainel`, que continua fazendo apenas GET.
struct RegistroDeAbastecimento: Sendable {
    private let endereco: EnderecoDoPainel
    private let sessao: URLSession

    private struct Guardado: Decodable { let id: String }
    private struct Motivo: Decodable { let erro: String? }

    init(endereco: EnderecoDoPainel, configuracao: URLSessionConfiguration) {
        self.endereco = endereco
        sessao = URLSession(configuration: configuracao, delegate: SemRedirecionamento(), delegateQueue: nil)
    }

    func encerrar() { sessao.invalidateAndCancel() }

    func enviar(_ abastecimento: PedidoDeAbastecimento) async throws {
        guard let url = endereco.url(de: .abastecimentos) else { throw ErroDoRegistro.semResposta(.respostaInvalida) }
        var pedido = URLRequest(url: url)
        pedido.httpMethod = "POST"
        pedido.setValue("application/json", forHTTPHeaderField: "Content-Type")
        pedido.setValue("application/json", forHTTPHeaderField: "Accept")
        pedido.httpBody = try JSONEncoder().encode(abastecimento)

        let dados: Data, resposta: URLResponse
        do {
            (dados, resposta) = try await sessao.data(for: pedido)
        } catch {
            let traduzido = ClienteDoPainel.traduzir(error)
            throw (traduzido as? ErroDoPainel).map(ErroDoRegistro.semResposta) ?? traduzido
        }
        switch (resposta as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200:
            // Só conta como guardado se vier o item.
            guard (try? JSONDecoder().decode(Guardado.self, from: dados)) != nil else { throw ErroDoRegistro.semResposta(.respostaInvalida) }
        case 400:
            let motivo = (try? JSONDecoder().decode(Motivo.self, from: dados))?.erro?.trimmingCharacters(in: .whitespacesAndNewlines)
            throw ErroDoRegistro.dados(motivo.flatMap { $0.isEmpty ? nil : String($0.prefix(120)) })
        case 403: throw ErroDoRegistro.semPermissao
        case 401, 404: throw ErroDoRegistro.semAcesso
        case 429: throw ErroDoRegistro.muitos
        default: throw ErroDoRegistro.semResposta(.foraDoAr)
        }
    }
}

/// Abastecimentos que ainda não chegaram ao servidor. Um arquivo por servidor: conectar de novo ao
/// mesmo carro continua a fila, e o que é de um carro nunca vai para outro.
struct ArquivoDosGuardados: Sendable {
    let url: URL

    init(ao lado: ArquivoDaUltimaLeitura, de endereco: EnderecoDoPainel) {
        let marca = SHA256.hash(data: Data(endereco.servidor.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
        let base = lado.url.deletingPathExtension()
        url = base.deletingLastPathComponent().appending(path: "\(base.lastPathComponent)-abastecimentos-\(marca).json")
    }

    /// Nulo quando há arquivo e ele não abriu: gravar por cima perderia a fila.
    func ler() -> [AbastecimentoGuardado]? {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        return (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode([AbastecimentoGuardado].self, from: $0) }
    }

    func gravar(_ fila: [AbastecimentoGuardado]) throws {
        if fila.isEmpty { return apagar() }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(fila).write(to: url, options: [.atomic, .completeFileProtection])
        var destino = url
        var valores = URLResourceValues()
        valores.isExcludedFromBackup = true
        try? destino.setResourceValues(valores)
    }

    func apagar() { try? FileManager.default.removeItem(at: url) }
}
