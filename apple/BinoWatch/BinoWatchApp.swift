import SwiftUI

@main
struct BinoWatchApp: App {
    @State private var receptor = ReceptorDoIPhone()

    var body: some Scene {
        WindowGroup {
            ResumoView(resumo: receptor.resumo)
        }
    }
}
