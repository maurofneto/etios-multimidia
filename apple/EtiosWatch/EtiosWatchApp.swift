import SwiftUI

@main
struct EtiosWatchApp: App {
    /// Único ponto a trocar quando o servidor existir.
    private let leitor: any LeitorDoCarro = LeitorDeExemplo()

    var body: some Scene {
        WindowGroup {
            ResumoView(leitor: leitor)
        }
    }
}
