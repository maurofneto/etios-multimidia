import Foundation

enum Textos {
    static let semDado = "Sem dado"

    /// "menos de 1 min", "12 min", "3 h", "2 dias". Falado por extenso para o VoiceOver.
    static func idade(_ segundos: TimeInterval, falada: Bool = false) -> String {
        let minutos = Int(max(0, segundos) / 60)
        switch minutos {
        case ..<1: return falada ? "menos de 1 minuto" : "menos de 1 min"
        case ..<60: return falada ? "\(minutos) \(minutos == 1 ? "minuto" : "minutos")" : "\(minutos) min"
        case ..<1440:
            let horas = minutos / 60
            return falada ? "\(horas) \(horas == 1 ? "hora" : "horas")" : "\(horas) h"
        default:
            let dias = minutos / 1440
            return "\(dias) \(dias == 1 ? "dia" : "dias")"
        }
    }

    /// "menos de 1 min", "26 min", "1h25". Para tempo de viagem, em que os minutos contam.
    static func duracao(_ segundos: TimeInterval) -> String {
        let minutos = Int((max(0, segundos) / 60).rounded())
        return minutos < 1 ? "menos de 1 min" : minutos < 60 ? "\(minutos) min" : "\(minutos / 60)h\(String(format: "%02d", minutos % 60))"
    }

    /// Autonomia é estimativa: a partir de 50 km, arredonda para a dezena.
    static func kmAproximado(_ km: Int) -> Int {
        km < 50 ? max(0, km) : Int((Double(km) / 10).rounded()) * 10
    }

    private static let brasil = Locale(identifier: "pt_BR")

    static func reais(_ valor: Decimal) -> String { valor.formatted(.currency(code: "BRL").locale(brasil)) }
    static func reais(_ valor: Double) -> String { valor.formatted(.currency(code: "BRL").locale(brasil)) }

    /// "24 de dezembro", com o ano só quando não é o atual.
    static func dia(_ data: Date, agora: Date = .now) -> String {
        let mesmoAno = Calendar.current.isDate(data, equalTo: agora, toGranularity: .year)
        let base = Date.FormatStyle(locale: brasil).day().month(.wide)
        return data.formatted(mesmoAno ? base : base.year())
    }

    /// "seg", "ter".
    static func diaDaSemana(_ data: Date) -> String {
        data.formatted(Date.FormatStyle(locale: brasil).weekday(.abbreviated)).replacingOccurrences(of: ".", with: "")
    }

    static func hora(_ data: Date) -> String {
        data.formatted(Date.FormatStyle(locale: brasil).hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
    }

    /// "2026-12" vira "Dezembro de 2026". O que não for um mês volta como veio.
    static func mes(_ chave: String) -> String {
        let p = chave.split(separator: "-").compactMap { Int($0) }
        guard p.count == 2, (1...12).contains(p[1]),
              let data = Calendar(identifier: .gregorian).date(from: DateComponents(year: p[0], month: p[1], day: 15)) else { return chave }
        let nome = data.formatted(Date.FormatStyle(locale: brasil).month(.wide))
        return "\(nome.prefix(1).uppercased())\(nome.dropFirst()) de \(p[0])"
    }

    static func numero(_ valor: Double, casas: Int = 0) -> String {
        valor.formatted(.number.precision(.fractionLength(0...casas)).locale(Locale(identifier: "pt_BR")))
    }
}
