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
        case .muitos: "Muitas consultas seguidas, tente mais tarde."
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

extension RascunhoDeAbastecimento.Problema {
    var mensagem: String {
        switch self {
        case .litros: "Confira os litros: use um número até 150, como 30,5."
        case .preco: "Confira o preço por litro: use um valor entre 0,50 e 20,00, como 4,19."
        case .combustivel: "Escolha etanol ou gasolina."
        }
    }
}

extension RecusaDoRegistro {
    var mensagem: String {
        switch self {
        case .dados(let motivo): motivo.map { "O painel não aceitou: \($0)" } ?? "O painel não aceitou estes dados. Confira os valores."
        case .semPermissao: "Este iPhone não pode registrar. Libere no painel do carro, em Ajustes > Conexões > Celulares."
        }
    }
}

extension ModeloDeAbastecimentos.Falha {
    var mensagem: String {
        switch self {
        case .registro(.dados(let motivo)): RecusaDoRegistro.dados(motivo).mensagem
        case .registro(.semPermissao): RecusaDoRegistro.semPermissao.mensagem
        case .registro(.centralDesligada): "A central está desligada."
        case .registro(.muitos): "Muitos registros seguidos, tente mais tarde."
        case .registro(.semAcesso): ErroDoPainel.recusado.mensagem
        case .registro(.semResposta(let erro)): erro.mensagem
        case .naoGuardou: "Não consegui guardar neste iPhone. Tente de novo."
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

extension ErroDoPainel {
    /// Na busca, uma recusa quer dizer que o painel ainda não tem a rota: o acesso já foi aceito nesta tela.
    var mensagemDaBusca: String {
        switch self {
        case .recusado: "O painel não deixou este iPhone buscar lugares."
        case .muitos: "Muitas buscas seguidas, tente mais tarde."
        default: mensagem
        }
    }
}

extension ErroDoEnvio {
    var mensagemDaConversa: String {
        switch self {
        case .dados(let motivo): motivo.map { "O painel não aceitou: \($0)" } ?? "O painel não aceitou esta pergunta."
        case .semPermissao: "Este iPhone não pode perguntar ao Bino."
        case .semAcesso: ErroDoPainel.recusado.mensagem
        case .centralDesligada: "A central está desligada."
        case .muitos: "Muitas perguntas seguidas, tente mais tarde."
        case .semResposta(let erro): erro.mensagem
        }
    }

    var mensagemDoDestino: String {
        switch self {
        case .dados("casa não salva"), .dados("trabalho não salvo"): "Esse endereço não está salvo na central."
        case .dados(let motivo): motivo.map { "O painel não aceitou: \($0)" } ?? "O painel não aceitou este destino."
        case .semPermissao: "Este iPhone não pode enviar destinos."
        case .semAcesso: ErroDoPainel.recusado.mensagem
        case .centralDesligada: "A central está desligada."
        case .muitos: "Muitos envios seguidos, tente mais tarde."
        case .semResposta(let erro): "\(erro.mensagem) Não sei se o destino chegou. Pode enviar de novo: ele não se repete."
        }
    }
}

extension EnvioDeDestino {
    var textoDoEstado: String {
        switch situacao {
        case .aguardando: "Enviado. Aparece na central quando ela estiver ligada."
        case .mostrado: "Já está na tela da central. Falta tocar em Iniciar no carro."
        case .aceito: "Aceito na central."
        case .recusado: "Recusado na central."
        case .vencido: "Venceu sem resposta. Envie de novo se ainda precisar."
        case nil: "Enviado para a central."
        }
    }
}

extension EstadoDoCarro {
    var textoSemPosicao: String {
        switch localizacao {
        case .andando: "Aparece quando estacionar"
        case .semPermissao: "Libere no painel"
        case .parado, nil: Textos.semDado
        }
    }
}

extension ErroDoEnvio {
    var mensagemDoComando: String {
        switch self {
        case .dados(let motivo): motivo.map { "O painel não aceitou: \($0)" } ?? "O painel não aceitou este comando."
        case .semPermissao: "Este iPhone não pode mandar comandos. Com o carro parado, abra no painel Ajustes > Conexões > Celulares e ligue \"comandos\"."
        case .semAcesso: ErroDoPainel.recusado.mensagem
        case .centralDesligada: "A central está desligada."
        case .muitos: "Muitos comandos seguidos, tente mais tarde."
        case .semResposta(let erro): "\(erro.mensagem) Não sei se o comando chegou. Pode enviar de novo: ele não se repete."
        }
    }
}

extension ComandoEnviado.Estado {
    var texto: String {
        switch self {
        case .aguardando: "Esperando a central. Falta tocar em Fazer no carro."
        case .feito: "Feito na central."
        case .recusado: "Recusado na central."
        case .vencido: "Venceu sem resposta. Envie de novo se ainda precisar."
        }
    }
}
