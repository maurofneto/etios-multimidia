import Foundation
import Observation
import WatchConnectivity

/// Guarda o último resumo que o iPhone mandou. Não fala com o servidor.
@MainActor @Observable
final class ReceptorDoIPhone: NSObject {
    private(set) var resumo: ResumoParaWatch?
    @ObservationIgnored private let chave = "ultimo-resumo"

    override init() {
        super.init()
        resumo = UserDefaults.standard.dictionary(forKey: chave).flatMap(ResumoParaWatch.init(contexto:))
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    private func receber(_ novo: ResumoParaWatch?) {
        resumo = novo
        if let novo {
            UserDefaults.standard.set(novo.contexto, forKey: chave)
        } else {
            UserDefaults.standard.removeObject(forKey: chave)
        }
    }
}

extension ReceptorDoIPhone: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith estado: WCSessionActivationState, error: (any Error)?) {
        // Vazio aqui só quer dizer que nada chegou ainda: mantém o que estava guardado.
        let contexto = session.receivedApplicationContext
        guard !contexto.isEmpty else { return }
        let novo = ResumoParaWatch(contexto: contexto)
        Task { @MainActor in receber(novo) }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext contexto: [String: Any]) {
        let novo = ResumoParaWatch(contexto: contexto)
        Task { @MainActor in receber(novo) }
    }
}
