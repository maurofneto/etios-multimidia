import Foundation

/// Lista fechada do contrato. O que o Bino pedir fora dela é ignorado.
enum Comando: String, Codable, CaseIterable, Sendable {
    case midia_alternar, midia_proxima, midia_anterior
    case voz_normal, voz_menos, voz_alertas, voz_mudo
    case tema_claro, tema_escuro, tema_auto
    case cancelar_rota
}

/// O mesmo `pedido` se repete na nova tentativa, e a central recebe um comando só.
struct PedidoDeComando: Encodable, Equatable, Sendable {
    var pedido = UUID().uuidString
    var cmd: Comando
}

struct ComandoEnviado: Decodable, Equatable, Sendable {
    enum Estado: String, Decodable, Sendable { case aguardando, feito, recusado, vencido }

    let id: String
    let estado: Estado
}

/// Manda um comando e consulta só o estado dele. Fica separado da leitura do painel.
struct ClienteDeComandos: Sendable {
    private let endereco: EnderecoDoPainel
    private let envio: EnvioAoPainel
    private let sessao: URLSession

    init(endereco: EnderecoDoPainel, configuracao: URLSessionConfiguration) {
        self.endereco = endereco
        envio = EnvioAoPainel(endereco: endereco, configuracao: configuracao)
        sessao = URLSession(configuration: configuracao, delegate: SemRedirecionamento(), delegateQueue: nil)
    }

    func encerrar() {
        envio.encerrar()
        sessao.invalidateAndCancel()
    }

    func enviar(_ pedido: PedidoDeComando) async throws -> ComandoEnviado {
        try await envio.enviar(pedido, para: .comandos, como: ComandoEnviado.self)
    }

    /// Nulo quando não deu para saber agora: quem chama tenta de novo.
    func estado(de id: String) async -> ComandoEnviado.Estado? {
        guard let url = endereco.url(doComando: id), let (dados, resposta) = try? await sessao.data(from: url),
              (resposta as? HTTPURLResponse)?.statusCode == 200
        else { return nil }
        return (try? JSONDecoder().decode(ComandoEnviado.self, from: dados))?.estado
    }
}
