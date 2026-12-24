import SwiftUI

@main
struct BinoWatchApp: App {
    @State private var receptor = ReceptorDoIPhone()

    var body: some Scene {
        WindowGroup {
            NavigationStack { ResumoView(resumo: receptor.resumo) }
        }
    }
}
