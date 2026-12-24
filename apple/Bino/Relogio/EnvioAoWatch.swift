import Foundation
import UIKit
import WatchConnectivity

/// Manda ao Watch só `ResumoParaWatch` e, quando ele pergunta, `RespostaAoWatch`.
@MainActor
final class EnvioAoWatch: NSObject {
    private var pendente: [String: Any]?
    var atender: ((PedidoDoWatch) async -> RespostaAoWatch)?

    func ativar() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func enviar(_ resumo: ResumoParaWatch) { mandar(resumo.contexto) }
    func desconectar() { mandar(ResumoParaWatch.contextoDeDesconexao) }

    /// O Watch pode acordar o app em segundo plano: pede tempo para a resposta chegar.
    private func responder(_ pedido: PedidoDoWatch?) async -> RespostaAoWatch {
        guard let pedido, let atender else { return .falha("Atualize o Bino no iPhone.") }
        var tempo = UIBackgroundTaskIdentifier.invalid
        tempo = UIApplication.shared.beginBackgroundTask {
            UIApplication.shared.endBackgroundTask(tempo)
            tempo = .invalid
        }
        defer { if tempo != .invalid { UIApplication.shared.endBackgroundTask(tempo) } }
        return await atender(pedido)
    }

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

    nonisolated func session(_ session: WCSession, didReceiveMessage m: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        let pedido = PedidoDoWatch(mensagem: m)
        nonisolated(unsafe) let devolver = replyHandler
        Task { @MainActor in devolver(await responder(pedido).mensagem) }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    /// Troca de relógio: ativa de novo para o novo par.
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }
}
