import Foundation

/// O que se sabe do carro. Campo nulo quer dizer "Sem dado": nada é completado por palpite.
struct EstadoDoCarro: Equatable, Sendable, Codable {
    enum Combustivel: String, Sendable, Codable {
        case etanol = "Etanol"
        case gasolina = "Gasolina"
    }

    struct Posicao: Equatable, Sendable {
        var latitude: Double
        var longitude: Double
    }

    enum Localizacao: Equatable, Sendable { case parado(Posicao), andando, semPermissao }

    struct Viagem: Equatable, Sendable, Codable {
        var inicio: Date
        var km: Double
        var fim: Date?
        var kmPorLitro: Double?
        var custo: Double?
        /// Só na memória: diz por onde a pessoa anda, e não vai para o arquivo guardado no aparelho.
        var destino: String?
        var velocidadeMaxima: Double?

        private enum CodingKeys: String, CodingKey { case inicio, km, fim, kmPorLitro, custo, velocidadeMaxima }

        /// Em km/h, contando as paradas.
        var velocidadeMedia: Double? {
            guard let fim, fim.timeIntervalSince(inicio) >= 60 else { return nil }
            return km / (fim.timeIntervalSince(inicio) / 3600)
        }
    }

    enum Situacao: Equatable, Sendable {
        case emMovimento, ligado, simulacao, semNenhumaLeitura
        case semLeituraHa(TimeInterval)
    }

    var leituraEm: Date?
    var velocidade: Double?
    /// O painel grava simulações na mesma tabela. Elas nunca contam como leitura do carro.
    var emSimulacao = false
    /// Só na memória: a localização não vai para o arquivo guardado no aparelho.
    var localizacao: Localizacao?

    /// De 0 a 1.
    var nivelDoTanque: Double?
    var tanqueEstimado = false
    var capacidadeDoTanque: Double?
    /// Litros que a conta da autonomia deixa de fora.
    var reservaDoTanque: Double?

    var bateriaV: Double?
    var motorC: Double?

    var autonomiaKm: Int?
    var faixaKm: ClosedRange<Int>?
    /// O servidor ainda não tem consumo medido e usou um valor padrão.
    var autonomiaSemConsumoMedido = false
    var kmPorLitro: Double?
    var combustivel: Combustivel?
    var viagens: [Viagem]?
    var manutencao: Manutencao?
    /// Alguma parte não atualizou e mostra o valor anterior.
    var incompleto = false

    private enum CodingKeys: String, CodingKey {
        case leituraEm, velocidade, emSimulacao, nivelDoTanque, tanqueEstimado, autonomiaKm, faixaKm
        case capacidadeDoTanque, reservaDoTanque, bateriaV, motorC
        case autonomiaSemConsumoMedido, kmPorLitro, combustivel, viagens, manutencao, incompleto
    }

    func situacao(em agora: Date) -> Situacao {
        if emSimulacao { return .simulacao }
        guard let leituraEm else { return .semNenhumaLeitura }
        let idade = max(0, agora.timeIntervalSince(leituraEm))
        guard idade < 120 else { return .semLeituraHa(idade) }
        return (velocidade ?? 0) > 3 ? .emMovimento : .ligado
    }

    /// A viagem em andamento. O fim dela é a leitura mais nova quando a lista chegou, e a lista só se renova a cada 2 min.
    func viagemAtual(em agora: Date) -> Viagem? {
        switch situacao(em: agora) {
        case .emMovimento, .ligado: break
        case .simulacao, .semNenhumaLeitura, .semLeituraHa: return nil
        }
        guard let ultima = viagens?.max(by: { $0.inicio < $1.inicio }), let fim = ultima.fim, agora.timeIntervalSince(fim) < 300 else { return nil }
        return ultima
    }

    /// Parar no sinal não tira a tela de viagem.
    func naEstrada(em agora: Date) -> Bool { situacao(em: agora) == .emMovimento || viagemAtual(em: agora) != nil }

    func viagensDeHoje(em agora: Date, calendario: Calendar = .current) -> (quantidade: Int, km: Double)? {
        guard let viagens else { return nil }
        let deHoje = viagens.filter { calendario.isDate($0.inicio, inSameDayAs: agora) }
        return (deHoje.count, deHoje.reduce(0) { $0 + $1.km })
    }

    /// Os últimos dias, do mais antigo para hoje. Dia sem viagem entra com zero.
    func dias(_ quantos: Int = 7, ate agora: Date, calendario: Calendar = .current) -> [(dia: Date, km: Double)]? {
        guard let viagens else { return nil }
        let hoje = calendario.startOfDay(for: agora)
        return (0..<quantos).reversed().compactMap { atras in
            guard let dia = calendario.date(byAdding: .day, value: -atras, to: hoje) else { return nil }
            return (dia, viagens.filter { calendario.isDate($0.inicio, inSameDayAs: dia) }.reduce(0) { $0 + $1.km })
        }
    }

    var litrosNoTanque: Double? {
        guard let nivelDoTanque, let capacidadeDoTanque else { return nil }
        return nivelDoTanque * capacidadeDoTanque
    }

    /// De 0 a 1, onde começa a reserva na barra do tanque.
    var marcaDaReserva: Double? {
        guard let reservaDoTanque, let capacidadeDoTanque, capacidadeDoTanque > 0, reservaDoTanque > 0, reservaDoTanque < capacidadeDoTanque else { return nil }
        return reservaDoTanque / capacidadeDoTanque
    }

    var resumoParaWatch: ResumoParaWatch {
        ResumoParaWatch(autonomiaKm: autonomiaKm, nivelDoTanque: nivelDoTanque, leituraEm: leituraEm)
    }
}

struct Manutencao: Equatable, Sendable, Codable {
    enum Status: Int, Sendable, Codable, Comparable {
        case semDado, ok, logo, vencido
        static func < (a: Status, b: Status) -> Bool { a.rawValue < b.rawValue }
    }

    struct Item: Equatable, Sendable, Codable {
        var nome: String
        var status: Status
        var faltaKm: Double?
        var faltaDias: Double?
        var cadaKm: Double?
        var cadaMeses: Double?

        /// De 0 a 1, quanto do prazo já passou. Vale o que estiver mais perto de vencer.
        var usado: Double? {
            func parte(_ falta: Double?, _ total: Double?) -> Double? {
                guard let falta, let total, total > 0 else { return nil }
                return min(1, max(0, 1 - falta / total))
            }
            return [parte(faltaKm, cadaKm), parte(faltaDias, cadaMeses.map { $0 * 30.44 })].compactMap(\.self).max()
        }

        /// Aproxima km em dias (cerca de 30 km por dia) só para ordenar.
        fileprivate var urgencia: Double {
            min(faltaKm.map { $0 / 30 } ?? .infinity, faltaDias ?? .infinity)
        }
    }

    var itens: [Item]

    var pior: Status { itens.map(\.status).max() ?? .semDado }

    /// O item mais urgente entre os que têm dado.
    var proximo: Item? {
        itens.filter { $0.status == pior && $0.status != .semDado }.min { $0.urgencia < $1.urgencia }
    }
}
