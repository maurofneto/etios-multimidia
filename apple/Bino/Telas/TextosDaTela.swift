import Foundation

extension ErroDoPainel {
    var mensagem: String {
        switch self {
        case .semInternet: "O iPhone está sem internet."
        case .foraDoAr: "O painel do carro não respondeu."
        case .conexaoInsegura: "A conexão segura com o carro falhou."
        case .recusado: "O painel não aceita mais este iPhone. Conecte de novo ao carro."
        case .respostaInvalida: "O painel respondeu algo que o app não entende."
        case .cofre: "Não consegui abrir o acesso guardado neste iPhone."
        }
    }
}

extension EnderecoDoPainel.Invalido {
    var mensagem: String {
        switch self {
        case .vazio: "Cole o endereço do painel."
        case .semHTTPS: "O endereço precisa começar com https://"
        case .formato: "Esse não parece o endereço do painel. Copie o endereço completo, com o código no fim."
        }
    }
}

extension ConviteDeLigacao.Invalido {
    var mensagem: String {
        switch self {
        case .outroQR: "Este não é o código do painel."
        case .servidor: "Este app só conecta pelo QR Code."
        case .codigo: "O código tem 6 números."
        }
    }
}

extension ErroDaLigacao {
    var mensagem: String {
        switch self {
        case .codigoRecusado: "Código errado ou vencido. Gere outro no painel do carro."
        case .muitasTentativas: "Foram muitas tentativas. Espere alguns minutos e gere outro código."
        case .semResposta(let erro): "\(erro.mensagem) Tente de novo. Se o código não servir mais, gere outro no painel."
        case .guardadoSemTeste(let erro): "O acesso novo está guardado, mas falta testar. \(erro.mensagem)"
        }
    }
}

/// Nulo para o cancelamento, que não é um problema para mostrar.
func mensagemDeLigacao(_ erro: any Error) -> String? {
    switch erro {
    case let erro as ErroDaLigacao: erro.mensagem
    case let erro as ErroDoPainel: erro.mensagem
    case let erro as ConviteDeLigacao.Invalido: erro.mensagem
    case let erro as EnderecoDoPainel.Invalido: erro.mensagem
    default: nil
    }
}

extension EstadoDoCarro {
    func textoDaSituacao(em agora: Date, falado: Bool = false) -> String {
        switch situacao(em: agora) {
        case .emMovimento: "Em movimento"
        case .ligado: "Ligado"
        case .simulacao: "Painel em simulação, sem leitura do carro"
        case .semNenhumaLeitura: "Nenhuma leitura do carro ainda"
        case .semLeituraHa(let idade): "Sem leitura há \(Textos.idade(idade, falada: falado))"
        }
    }

    func textoDeViagens(em agora: Date, calendario: Calendar = .current) -> String {
        guard let hoje = viagensDeHoje(em: agora, calendario: calendario) else { return Textos.semDado }
        return hoje.quantidade == 0 ? "Nenhuma hoje" : "\(hoje.quantidade) hoje, \(Textos.numero(hoje.km)) km"
    }

    var textoDeCombustivel: String {
        // Espaço fixo e U+2060 impedem a quebra de linha no meio de "8,4 km/l".
        let consumo = kmPorLitro.map { "\(Textos.numero($0, casas: 1))\u{00A0}km\u{2060}/\u{2060}l" }
        let partes = [consumo, combustivel?.rawValue].compactMap { $0 }
        return partes.isEmpty ? Textos.semDado : partes.joined(separator: ", ")
    }

    var textoDaFaixa: String? {
        guard autonomiaKm != nil, let faixaKm else { return nil }
        return "Entre \(Textos.kmAproximado(faixaKm.lowerBound)) e \(Textos.kmAproximado(faixaKm.upperBound)) km"
    }
}

extension Manutencao {
    var texto: String {
        guard let proximo else { return Textos.semDado }
        let prazo = proximo.prazo.map { ", \($0)" } ?? ""
        return switch pior {
        case .vencido: "Vencida: \(proximo.nome)\(prazo)"
        case .logo: "Perto do prazo: \(proximo.nome)\(prazo)"
        case .ok: "Em dia. Próxima: \(proximo.nome)\(prazo)"
        case .semDado: Textos.semDado
        }
    }
}

extension Manutencao.Item {
    /// O prazo que chega primeiro, em km ou em dias.
    var prazo: String? {
        let emDias = faltaDias ?? .infinity
        if let faltaKm, faltaKm / 30 <= emDias {
            let km = Textos.numero(abs(faltaKm))
            return faltaKm > 0 ? "em \(km) km" : "passou \(km) km"
        }
        guard let faltaDias else { return nil }
        let dias = Textos.numero(abs(faltaDias)), nome = abs(faltaDias) == 1 ? "dia" : "dias"
        return faltaDias > 0 ? "em \(dias) \(nome)" : "passou \(dias) \(nome)"
    }
}
