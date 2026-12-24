import SwiftUI

/// A presença do Bino: uma linha de pontos que vira onda ao ouvir ou falar e corre quando ele pensa.
struct LinhaDoBino: View {
    enum Estado { case parado, ouvindo, pensando, falando }

    let estado: Estado
    @Environment(\.accessibilityReduceMotion) private var semMovimento

    static let pontos = 33

    /// Altura e opacidade de cada ponto. `t` nulo desenha a forma sem movimento.
    nonisolated static func ponto(_ i: Int, _ estado: Estado, _ t: Double?) -> (altura: Double, opacidade: Double) {
        let meio = Double(pontos - 1) / 2, distancia = abs(Double(i) - meio) / meio
        let brilho = 1 - 0.84 * distancia, x = Double(i)
        switch estado {
        case .parado: return (4, brilho)
        case .ouvindo, .falando:
            let ritmo = estado == .ouvindo ? 7.0 : 5.0, fase = (t ?? 0) * ritmo
            let onda = abs(sin(x * 0.55 + fase) * 0.6 + sin(x * 0.23 - fase * 0.7) * 0.4)
            return (4 + 30 * onda * (1 - distancia * distancia), brilho)
        case .pensando:
            guard let t else { return (4, brilho * 0.6) }
            let cabeca = (t * 0.9).truncatingRemainder(dividingBy: 1) * Double(pontos + 10) - 5
            return (4, max(0.16, 1 - abs(x - cabeca) / 6))
        }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: estado == .parado || semMovimento)) { relogio in
            Canvas { contexto, tamanho in
                let t = semMovimento ? nil : relogio.date.timeIntervalSinceReferenceDate
                // No Watch cabem menos pontos: a linha encolhe e o brilho continua no meio.
                let cabem = max(1, min(Self.pontos, Int((tamanho.width + 4) / 8)))
                let inicio = (tamanho.width - Double(cabem * 8 - 4)) / 2
                for n in 0..<cabem {
                    let i = cabem == 1 ? Self.pontos / 2 : n * (Self.pontos - 1) / (cabem - 1)
                    let p = Self.ponto(i, estado, t)
                    let forma = CGRect(x: inicio + Double(n) * 8, y: (tamanho.height - p.altura) / 2, width: 4, height: p.altura)
                    contexto.fill(Path(roundedRect: forma, cornerRadius: 2), with: .color(Tema.acao.opacity(p.opacidade)))
                }
            }
        }
        .frame(height: 40)
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }
}
