import SwiftUI

@main
struct EtiosApp: App {
    @State private var modelo = ModeloDoInicio(watch: EnvioAoWatch())

    var body: some Scene {
        WindowGroup {
            InicioView(modelo: modelo)
        }
    }
}
