import Foundation
import WatchConnectivity

/// Manda ao Watch só o que está em `ResumoParaWatch`.
@MainActor
final class EnvioAoWatch: NSObject {
    private var pendente: [String: Any]?

    func ativar() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func enviar(_ resumo: ResumoParaWatch) { mandar(resumo.contexto) }
    func desconectar() { mandar(ResumoParaWatch.contextoDeDesconexao) }

    private func mandar(_ contexto: [String: Any]) {
        pendente = contexto
        tentar()
    }

    private func tentar() {
        guard WCSession.isSupported(), let pendente else { return }
        let sessao = WCSession.default
        guard sessao.activationState == .activated, sessao.isPaired, sessao.isWatchAppInstalled else { return }
        if (try? sessao.updateApplicationContext(pendente)) != nil { self.pendente = nil }
    }
}

extension EnvioAoWatch: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith estado: WCSessionActivationState, error: (any Error)?) {
        Task { @MainActor in tentar() }
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in tentar() }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    /// Troca de relógio: ativa de novo para o novo par.
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }
}
