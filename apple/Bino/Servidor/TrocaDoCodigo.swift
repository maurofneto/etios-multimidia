import Foundation

enum ErroDaLigacao: Error, Equatable {
    /// Código vencido, usado ou inválido.
    case codigoRecusado
    case muitasTentativas
    /// Não deu para saber se o servidor chegou a gastar o código.
    case semResposta(ErroDoPainel)
    /// O token chegou e está guardado, mas o painel ainda não respondeu com ele.
    case guardadoSemTeste(ErroDoPainel)
}

/// Troca o código por um token. O outro POST do app é o do `RegistroDeAbastecimento`.
/// Fica fora do `ClienteDoPainel`, que continua fazendo apenas GET.
struct TrocaDoCodigo {
    let configuracao: URLSessionConfiguration

    private struct Resposta: Decodable { let token: String }

    func trocar(_ convite: ConviteDeLigacao) async throws -> EnderecoDoPainel {
        guard let url = convite.url else { throw ErroDoPainel.respostaInvalida }
        var pedido = URLRequest(url: url)
        pedido.httpMethod = "POST"
        pedido.setValue("application/json", forHTTPHeaderField: "Content-Type")
        pedido.setValue("application/json", forHTTPHeaderField: "Accept")
        // Nome genérico de propósito: o nome do aparelho costuma ter o nome da pessoa.
        pedido.httpBody = Data(#"{"nome":"iPhone"}"#.utf8)

        let sessao = URLSession(configuration: configuracao, delegate: SemRedirecionamento(), delegateQueue: nil)
        defer { sessao.invalidateAndCancel() }
        let dados: Data, resposta: URLResponse
        do {
            (dados, resposta) = try await sessao.data(for: pedido)
        } catch {
            let traduzido = ClienteDoPainel.traduzir(error)
            throw (traduzido as? ErroDoPainel).map(ErroDaLigacao.semResposta) ?? traduzido
        }
        switch (resposta as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200: break
        case 404: throw ErroDaLigacao.codigoRecusado
        case 429: throw ErroDaLigacao.muitasTentativas
        case 500...: throw ErroDaLigacao.semResposta(.foraDoAr)
        default: throw ErroDoPainel.respostaInvalida
        }
        guard let token = try? JSONDecoder().decode(Resposta.self, from: dados).token,
              let endereco = convite.endereco(comToken: token)
        else { throw ErroDoPainel.respostaInvalida }
        return endereco
    }
}
