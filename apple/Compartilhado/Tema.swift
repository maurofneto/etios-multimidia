import SwiftUI
import UIKit

/// Cores do app. No tema claro, os tons são mais escuros para manter o contraste do texto.
enum Tema {
    static let fundo = cor(escuro: 0x0B0B0C, claro: 0xF2F2F7)
    static let cartao = cor(escuro: 0x1C1C1E, claro: 0xFFFFFF)
    static let trilho = cor(escuro: 0x2C2C2E, claro: 0xDEDEE4)
    static let texto = cor(escuro: 0xF5F5F7, claro: 0x0B0B0C)
    static let secundario = cor(escuro: 0xA1A1A6, claro: 0x5F5F66)
    static let acao = cor(escuro: 0x3E8BFF, claro: 0x0A66D0)
    /// Fundo de botão com texto branco: o azul de `acao` no escuro é claro demais para isso.
    static let botao = cor(escuro: 0x0A6FE0, claro: 0x0A6FE0)
    static let ok = cor(escuro: 0x30D158, claro: 0x1B7F3B)
    static let atencao = cor(escuro: 0xFF9F0A, claro: 0xA85A00)
    static let perigo = cor(escuro: 0xFF453A, claro: 0xC9211A)

    private static func cor(escuro: UInt32, claro: UInt32) -> Color {
        #if os(watchOS)
        Color(uiColor: UIColor(hex: escuro)) // o Watch só tem fundo escuro
        #else
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: escuro) : UIColor(hex: claro) })
        #endif
    }
}

private extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}
