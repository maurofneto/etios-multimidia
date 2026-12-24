import SwiftUI

@main
struct EtiosApp: App {
    /// Único ponto a trocar quando o servidor existir.
    private let leitor: any LeitorDoCarro = LeitorDeExemplo()

    var body: some Scene {
        WindowGroup {
            InicioView(leitor: leitor)
        }
    }
}
