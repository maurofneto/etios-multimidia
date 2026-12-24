import MessageUI
import SwiftUI

/// A tela de escrever do próprio iPhone. O app não sabe o que foi enviado, e só a pessoa toca em Enviar.
struct EscreverEmailView: UIViewControllerRepresentable {
    let email: EmailPreparado
    @Environment(\.dismiss) private var fechar

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let c = MFMailComposeViewController()
        c.setToRecipients(email.para.map { [$0] })
        c.setSubject(email.assunto)
        c.setMessageBody(email.texto, isHTML: false)
        c.mailComposeDelegate = context.coordinator
        return c
    }

    func updateUIViewController(_ c: MFMailComposeViewController, context: Context) {}
    func makeCoordinator() -> Fim { Fim { fechar() } }

    final class Fim: NSObject, @preconcurrency MFMailComposeViewControllerDelegate {
        let fechar: () -> Void
        init(_ fechar: @escaping () -> Void) { self.fechar = fechar }
        @MainActor func mailComposeController(_ c: MFMailComposeViewController, didFinishWith r: MFMailComposeResult, error: (any Error)?) { fechar() }
    }
}
