import SwiftUI

@main
struct BinoApp: App {
    @State private var modelo = ModeloDoInicio(watch: EnvioAoWatch())

    var body: some Scene {
        WindowGroup {
            InicioView(modelo: modelo)
        }
    }
}
