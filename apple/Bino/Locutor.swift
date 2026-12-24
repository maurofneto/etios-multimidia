import AVFoundation
import Observation

/// Lê em voz alta a resposta de uma pergunta falada.
@MainActor @Observable
final class Locutor: NSObject {
    private(set) var falando = false
    @ObservationIgnored private let voz = AVSpeechSynthesizer()
    @ObservationIgnored private var atual: AVSpeechUtterance?

    override init() {
        super.init()
        voz.delegate = self
    }

    func falar(_ texto: String) {
        parar()
        guard !texto.isEmpty else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: .duckOthers)
        try? AVAudioSession.sharedInstance().setActive(true)
        let fala = AVSpeechUtterance(string: texto)
        fala.voice = AVSpeechSynthesisVoice(language: "pt-BR")
        (atual, falando) = (fala, true)
        voz.speak(fala)
    }

    func parar() {
        guard falando else { return }
        voz.stopSpeaking(at: .immediate)
        encerrar()
    }

    private func encerrar() {
        (atual, falando) = (nil, false)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func acabou(_ id: ObjectIdentifier) {
        if let atual, ObjectIdentifier(atual) == id { encerrar() }
    }
}

extension Locutor: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish fala: AVSpeechUtterance) {
        let id = ObjectIdentifier(fala)
        Task { @MainActor in acabou(id) }
    }
}
