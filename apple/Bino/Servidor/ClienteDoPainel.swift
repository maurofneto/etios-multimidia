import Foundation

/// Erros sem detalhe técnico de propósito: o erro original da rede carrega o endereço com o token.
enum ErroDoPainel: Error, Equatable {
    case semInternet, foraDoAr, conexaoInsegura, recusado, respostaInvalida, cofre, muitos
}

/// Faz GET nas rotas de `RotaDoPainel` e nada mais.
struct ClienteDoPainel: Sendable {
    private let endereco: EnderecoDoPainel
    private let sessao: URLSession

    init(endereco: EnderecoDoPainel, configuracao: URLSessionConfiguration = Self.configuracaoPadrao) {
        self.endereco = endereco
        sessao = URLSession(configuration: configuracao, delegate: SemRedirecionamento(), delegateQueue: nil)
    }

    static var configuracaoPadrao: URLSessionConfiguration {
        let c = URLSessionConfiguration.ephemeral
        c.urlCache = nil
        c.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        c.httpCookieStorage = nil
        c.httpShouldSetCookies = false
        c.urlCredentialStorage = nil
        c.waitsForConnectivity = false
        c.timeoutIntervalForRequest = 10
        c.timeoutIntervalForResource = 20
        return c
    }

    func encerrar() { sessao.invalidateAndCancel() }

    func ler<T: Decodable>(_ rota: RotaDoPainel, busca: String? = nil, como tipo: T.Type) async throws -> T {
        guard let url = endereco.url(de: rota, busca: busca) else { throw ErroDoPainel.respostaInvalida }
        var pedido = URLRequest(url: url)
        pedido.httpMethod = "GET"
        pedido.setValue("application/json", forHTTPHeaderField: "Accept")

        let dados: Data, resposta: URLResponse
        do {
            (dados, resposta) = try await sessao.data(for: pedido)
        } catch {
            throw Self.traduzir(error)
        }
        guard let http = resposta as? HTTPURLResponse else { throw ErroDoPainel.respostaInvalida }
        switch http.statusCode {
        case 200: break
        case 401, 403, 404: throw ErroDoPainel.recusado
        case 429: throw ErroDoPainel.muitos
        case 500...: throw ErroDoPainel.foraDoAr
        default: throw ErroDoPainel.respostaInvalida
        }
        do {
            return try JSONDecoder().decode(tipo, from: dados)
        } catch {
            throw ErroDoPainel.respostaInvalida
        }
    }

    static func traduzir(_ erro: any Error) -> any Error {
        guard let url = erro as? URLError else {
            return erro is CancellationError ? erro : ErroDoPainel.foraDoAr
        }
        switch url.code {
        case .cancelled: return CancellationError()
        case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff, .callIsActive:
            return ErroDoPainel.semInternet
        case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate,
             .serverCertificateNotYetValid, .serverCertificateHasUnknownRoot, .clientCertificateRejected,
             .clientCertificateRequired, .appTransportSecurityRequiresSecureConnection:
            return ErroDoPainel.conexaoInsegura
        case .badServerResponse, .cannotParseResponse, .cannotDecodeContentData, .cannotDecodeRawData:
            return ErroDoPainel.respostaInvalida
        default: return ErroDoPainel.foraDoAr
        }
    }
}

/// O painel responde direto. Seguir um redirecionamento poderia levar o token a outro lugar.
final class SemRedirecionamento: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
