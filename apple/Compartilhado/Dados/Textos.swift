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

    /// Autonomia é estimativa: a partir de 50 km, arredonda para a dezena.
    static func kmAproximado(_ km: Int) -> Int {
        km < 50 ? max(0, km) : Int((Double(km) / 10).rounded()) * 10
    }

    static func numero(_ valor: Double, casas: Int = 0) -> String {
        valor.formatted(.number.precision(.fractionLength(0...casas)).locale(Locale(identifier: "pt_BR")))
    }
}
