import Foundation

/// Resposta de `/v3/direcao`. Nulo quer dizer "não medido", nunca zero.
struct Direcao: Decodable, Equatable, Sendable {
    struct Viagem: Decodable, Equatable, Identifiable, Sendable {
        struct Evento: Decodable, Equatable, Sendable {
            enum Tipo: String, Sendable { case freada, arrancada, curva }

            let t: Double
            var tipo: String?
            /// Só com a permissão de localização no painel.
            var lat: Double?
            var lon: Double?
        }

        let id: String
        let inicio: Double
        let fim: Double
        var km: Double?
        var motorista: String?
        var medida: Bool?
        var freadas: Double?
        var arrancadas: Double?
        var curvas: Double?
        var giro_alto_s: Double?
        var frio_exigido_s: Double?
        var parado_ligado_s: Double?
        var vmax: Double?
        var vmedia: Double?
        var kml: Double?
        var eventos: [Evento]?
    }

    struct Semana: Decodable, Equatable, Sendable {
        var motorista: String?
        var viagens: Double?
        var km: Double?
        var freadas_100km: Double?
        var arrancadas_100km: Double?
        var parado_ligado_s: Double?
        var kml: Double?
    }

    let viagens: [Viagem]
    let semana: [Semana]

    private enum Chave: String, CodingKey { case viagens, semana }

    /// Um item com defeito não derruba a lista.
    private struct Talvez<T: Decodable>: Decodable {
        let valor: T?
        init(from decoder: any Decoder) { valor = try? T(from: decoder) }
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Chave.self)
        var vistos = Set<String>()
        viagens = try c.decode([Talvez<Viagem>].self, forKey: .viagens).compactMap(\.valor)
            .filter { vistos.insert($0.id).inserted }.sorted { $0.inicio > $1.inicio }
        semana = (try? c.decode([Talvez<Semana>].self, forKey: .semana))?.compactMap(\.valor) ?? []
    }
}

extension Direcao.Viagem.Evento {
    var qual: Tipo? { tipo.flatMap(Tipo.init) }
    var nome: String {
        switch qual {
        case .freada: "Freada forte"
        case .arrancada: "Arrancada forte"
        case .curva: "Curva forte"
        case nil: "Evento"
        }
    }
    var ponto: (lat: Double, lon: Double)? {
        guard let lat, let lon, (-90...90).contains(lat), (-180...180).contains(lon) else { return nil }
        return (lat, lon)
    }
}

extension Direcao.Viagem {
    static let semMotorista = "Sem motorista"

    static func quem(_ motorista: String?) -> String {
        let nome = motorista?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return nome.isEmpty || nome.lowercased() == semMotorista.lowercased() ? semMotorista : nome
    }

    /// Nulo quando a viagem é da própria pessoa: repetir o nome dela em cada linha não diz nada.
    static func quem(_ motorista: String?, menos eu: String?) -> String? {
        let nome = quem(motorista)
        return nome != semMotorista && nome == eu ? nil : nome
    }

    var quem: String { Self.quem(motorista) }

    static func jeito(_ trancos: Double) -> String { trancos <= 2 ? "Suave" : trancos <= 5 ? "Com alguns trancos" : "Brusca" }

    /// Nulo quando a viagem não foi medida.
    var jeito: String? {
        medida != false && (freadas != nil || arrancadas != nil || curvas != nil) ? Self.jeito((freadas ?? 0) + (arrancadas ?? 0) + (curvas ?? 0)) : nil
    }

    /// Em palavras, sem nota. Por exemplo: "Suave, 2 freadas fortes".
    var resumo: String {
        guard medida != false, freadas != nil || arrancadas != nil || curvas != nil else { return "Freadas e arrancadas não medidas" }
        let partes = [
            Self.contar(freadas, "freada forte", "freadas fortes"), Self.contar(arrancadas, "arrancada forte", "arrancadas fortes"),
            Self.contar(curvas, "curva forte", "curvas fortes"),
        ].compactMap(\.self)
        let total = Int((freadas ?? 0) + (arrancadas ?? 0) + (curvas ?? 0))
        return "\(Self.jeito(Double(total))), \(partes.isEmpty ? "sem trancos fortes" : partes.formatted(.list(type: .and).locale(Locale(identifier: "pt_BR"))))"
    }

    /// O que vale contar além dos trancos.
    var detalhes: [String] {
        var d: [String] = []
        if let s = giro_alto_s, s >= 1 { d.append("Giro alto por \(Self.tempo(s))") }
        if let s = frio_exigido_s, s >= 1 { d.append("Motor exigido ainda frio por \(Self.tempo(s))") }
        if let s = parado_ligado_s, s >= 60 { d.append("Parado com o motor ligado por \(Self.tempo(s))") }
        return d
    }

    /// Área com todos os pontos e folga. Nunca menor que 1 km, para as ruas aparecerem.
    var area: (lat: Double, lon: Double, altura: Double, largura: Double)? {
        let pontos = (eventos ?? []).compactMap(\.ponto)
        guard let s = pontos.map(\.lat).min(), let n = pontos.map(\.lat).max(), let o = pontos.map(\.lon).min(), let l = pontos.map(\.lon).max() else { return nil }
        return ((s + n) / 2, (o + l) / 2, max(0.01, (n - s) * 1.4), max(0.01, (l - o) * 1.4))
    }

    static func tempo(_ segundos: Double) -> String { segundos < 60 ? "\(Int(segundos)) s" : Textos.idade(segundos) }

    private static func contar(_ n: Double?, _ um: String, _ varios: String) -> String? {
        guard let n, n >= 1 else { return nil }
        return "\(Int(n)) \(Int(n) == 1 ? um : varios)"
    }
}

/// O jeito de dirigir em várias viagens, sem nota.
struct ResumoDaDirecao: Equatable, Sendable {
    var palavra: String
    var frase: String
    /// Nenhuma viagem medida nos últimos 7 dias: o resumo é das anteriores.
    var antigo: Bool
}

extension Direcao {
    func geral(em agora: Date) -> ResumoDaDirecao? {
        let medidas = viagens.filter { $0.medida != false && ($0.freadas != nil || $0.arrancadas != nil) }
        let recentes = medidas.filter { $0.inicio >= agora.timeIntervalSince1970 - 7 * 86_400 }
        let usadas = recentes.isEmpty ? medidas : recentes
        guard !usadas.isEmpty else { return nil }
        func soma(_ campo: KeyPath<Viagem, Double?>) -> Double { usadas.reduce(0) { $0 + ($1[keyPath: campo] ?? 0) } }
        let freadas = Int(soma(\.freadas))
        // Os mesmos cortes de uma viagem só, na média por viagem.
        let palavra = Viagem.jeito((soma(\.freadas) + soma(\.arrancadas) + soma(\.curvas)) / Double(usadas.count))
        let contagem = usadas.allSatisfy { $0.freadas == nil } ? "Freadas não medidas" : freadas == 0 ? "Nenhuma freada forte" : "\(freadas) \(freadas == 1 ? "freada forte" : "freadas fortes")"
        return .init(palavra: palavra, frase: "\(contagem) \(recentes.isEmpty ? "nas últimas viagens" : "na semana")", antigo: recentes.isEmpty)
    }

    /// A viagem medida que corresponde à da lista. As duas fontes marcam o começo com alguns minutos de diferença.
    func viagem(de v: EstadoDoCarro.Viagem) -> Viagem? {
        guard let fim = v.fim?.timeIntervalSince1970 else { return nil }
        let inicio = v.inicio.timeIntervalSince1970
        func junto(_ d: Viagem) -> Double { min(fim, d.fim) - max(inicio, d.inicio) }
        guard let achada = viagens.max(by: { junto($0) < junto($1) }) else { return nil }
        let menor = min(fim - inicio, achada.fim - achada.inicio)
        return menor > 0 && junto(achada) >= menor / 2 ? achada : nil
    }
}
