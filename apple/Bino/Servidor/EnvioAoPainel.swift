import Foundation

enum ErroDoEnvio: Error, Equatable {
    /// 400, com o motivo que o servidor escreveu.
    case dados(String?)
    /// 403: a permissão é por celular e fica no painel.
    case semPermissao
    /// 404: o painel não conhece mais este iPhone.
    case semAcesso
    /// 409, só nos comandos: sem a central ligada, ninguém faria o que foi pedido.
    case centralDesligada
    /// 429: o servidor limita os envios por hora em cada celular.
    case muitos
    /// Sem saber se o servidor recebeu. Repetir o mesmo pedido é seguro.
    case semResposta(ErroDoPainel)
}

/// As únicas rotas que recebem POST com o acesso do carro.
enum RotaDeEnvio: String, CaseIterable, Sendable {
    case abastecimentos = "v3/abastecimentos"
    case pergunta = "v3/bino/pergunta"
    case destinos = "v3/destinos"
    case comandos = "v3/comandos"
    case ia = "v3/bino/ia"
    case ferramenta = "v3/bino/ferramenta"
    case agenda = "v3/bino/agenda"
}

/// Faz POST nas rotas de `RotaDeEnvio` e nada mais. Fica fora do `ClienteDoPainel`, que continua fazendo apenas GET.
struct EnvioAoPainel: Sendable {
    private let endereco: EnderecoDoPainel
    private let sessao: URLSession
    private let fim = Fim()

    /// Criar um pedido em uma sessão encerrada derruba o app.
    private final class Fim: @unchecked Sendable {
        private let trava = NSLock()
        private var valor = false
        var chegou: Bool { trava.withLock { valor } }
        func marcar() { trava.withLock { valor = true } }
    }

    private struct Motivo: Decodable { let erro: String? }

    init(endereco: EnderecoDoPainel, configuracao: URLSessionConfiguration) {
        self.endereco = endereco
        sessao = URLSession(configuration: configuracao, delegate: SemRedirecionamento(), delegateQueue: nil)
    }

    func encerrar() {
        fim.marcar()
        sessao.invalidateAndCancel()
    }

    /// Só conta como recebido se a resposta tiver o formato combinado.
    func enviar<T: Decodable>(_ corpo: some Encodable, para rota: RotaDeEnvio, como tipo: T.Type) async throws -> T {
        try await enviar(JSONEncoder().encode(corpo), formato: "application/json", para: rota, como: tipo)
    }

    /// Pergunta gravada. O servidor transcreve e não guarda.
    func enviar<T: Decodable>(audio: Data, para rota: RotaDeEnvio, como tipo: T.Type) async throws -> T {
        try await enviar(audio, formato: "audio/mp4", para: rota, como: tipo)
    }

    private func enviar<T: Decodable>(_ corpo: Data, formato: String, para rota: RotaDeEnvio, como tipo: T.Type) async throws -> T {
        guard let url = endereco.url(de: rota) else { throw ErroDoEnvio.semResposta(.respostaInvalida) }
        var pedido = URLRequest(url: url)
        pedido.httpMethod = "POST"
        pedido.setValue(formato, forHTTPHeaderField: "Content-Type")
        pedido.setValue("application/json", forHTTPHeaderField: "Accept")
        pedido.httpBody = corpo

        guard !fim.chegou else { throw CancellationError() }
        let dados: Data, resposta: URLResponse
        do {
            (dados, resposta) = try await sessao.data(for: pedido)
        } catch {
            let traduzido = ClienteDoPainel.traduzir(error)
            throw (traduzido as? ErroDoPainel).map(ErroDoEnvio.semResposta) ?? traduzido
        }
        switch (resposta as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200:
            guard let valor = try? JSONDecoder().decode(tipo, from: dados) else { throw ErroDoEnvio.semResposta(.respostaInvalida) }
            return valor
        case 400:
            let motivo = (try? JSONDecoder().decode(Motivo.self, from: dados))?.erro?.trimmingCharacters(in: .whitespacesAndNewlines)
            throw ErroDoEnvio.dados(motivo.flatMap { $0.isEmpty ? nil : String($0.prefix(120)) })
        case 403: throw ErroDoEnvio.semPermissao
        case 401, 404: throw ErroDoEnvio.semAcesso
        case 409: throw ErroDoEnvio.centralDesligada
        case 413: throw ErroDoEnvio.dados("áudio grande demais")
        case 429: throw ErroDoEnvio.muitos
        default: throw ErroDoEnvio.semResposta(.foraDoAr)
        }
    }
}
