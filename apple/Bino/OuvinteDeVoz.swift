import AVFoundation
import Observation
import Speech

/// Ouve uma pergunta. Quando o iPhone reconhece pt-BR sozinho, devolve o texto e o áudio não sai dele.
/// Quando não, grava e devolve o áudio, que vai só ao servidor do carro.
@MainActor @Observable
final class OuvinteDeVoz {
    enum Ouvido: Equatable { case texto(String), audio(Data) }
    enum Modo { case parado, preparando, noAparelho, gravando }

    private(set) var modo = Modo.parado
    private(set) var texto = ""
    var problema: String?

    var ouvindo: Bool { modo != .parado }

    @ObservationIgnored private var motor: AVAudioEngine?
    @ObservationIgnored private var pedido: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var tarefa: SFSpeechRecognitionTask?
    @ObservationIgnored private var gravador: AVAudioRecorder?
    @ObservationIgnored private var espera: Task<Void, Never>?
    @ObservationIgnored private var aoTerminar: ((Ouvido) -> Void)?
    @ObservationIgnored private var ouviuVoz = false
    /// O iPhone disse que reconhece, mas falhou: as próximas perguntas vão gravadas.
    @ObservationIgnored private var aparelhoFalhou = false
    /// Aviso atrasado de uma escuta anterior é descartado.
    @ObservationIgnored private var vez = 0

    private static let pausa = 1.8, semFala = 8.0, maximo = 30.0, maximoDeBytes = 2_000_000

    /// Termina sozinho depois de uma pausa na fala.
    func ouvir(servidorOuve: Bool, aoTerminar: @escaping (Ouvido) -> Void) async {
        guard !ouvindo else { return }
        (modo, texto, problema, ouviuVoz) = (.preparando, "", nil, false)
        self.aoTerminar = aoTerminar
        vez += 1
        let minha = vez
        let microfone = await AVAudioApplication.requestRecordPermission()
        guard minha == vez else { return }
        guard microfone else { return falhar("Para perguntar por voz, libere o Microfone em Ajustes > Apps > Bino.") }
        let reconhecedor = aparelhoFalhou ? nil : await Self.reconhecedor()
        guard minha == vez else { return }
        guard reconhecedor != nil || servidorOuve else {
            return falhar("Este iPhone não reconhece a fala sozinho e o servidor do carro não está ouvindo agora. Escreva a pergunta.")
        }
        do {
            try AVAudioSession.sharedInstance().setCategory(.record, mode: .measurement, options: .duckOthers)
            try AVAudioSession.sharedInstance().setActive(true, options: .notifyOthersOnDeactivation)
            if let reconhecedor { try reconhecer(com: reconhecedor, vez: minha) } else { try gravar() }
        } catch {
            falhar("Não consegui usar o microfone. Escreva a pergunta.")
        }
    }

    /// Fecha o microfone e usa o que já foi entendido.
    func terminar() {
        let avisar = aoTerminar
        switch modo {
        case .parado: return
        case .preparando: cancelar()
        case .noAparelho:
            let final = texto.trimmingCharacters(in: .whitespacesAndNewlines)
            cancelar()
            if final.isEmpty { problema = "Não ouvi a pergunta. Tente de novo." } else { avisar?(.texto(final)) }
        case .gravando:
            gravador?.stop()
            let audio = ouviuVoz ? gravador.flatMap { try? Data(contentsOf: $0.url) } : nil
            cancelar()
            if let audio, !audio.isEmpty, audio.count <= Self.maximoDeBytes { avisar?(.audio(audio)) }
            else { problema = "Não ouvi a pergunta. Tente de novo." }
        }
    }

    /// Descarta o que foi dito.
    func cancelar() {
        guard ouvindo else { return }
        vez += 1
        espera?.cancel()
        motor?.stop()
        motor?.inputNode.removeTap(onBus: 0)
        pedido?.endAudio()
        tarefa?.cancel()
        gravador?.stop()
        gravador?.deleteRecording()
        (motor, pedido, tarefa, gravador, espera, aoTerminar) = (nil, nil, nil, nil, nil, nil)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        (modo, texto) = (.parado, "")
    }

    private func falhar(_ mensagem: String) {
        cancelar()
        problema = mensagem
    }

    // MARK: no aparelho

    private func reconhecer(com reconhecedor: SFSpeechRecognizer, vez minha: Int) throws {
        let pedido = SFSpeechAudioBufferRecognitionRequest()
        pedido.shouldReportPartialResults = true
        pedido.requiresOnDeviceRecognition = true
        let motor = AVAudioEngine()
        try Self.ligar(motor, em: pedido)
        (self.motor, self.pedido, modo) = (motor, pedido, .noAparelho)
        tarefa = Self.reconhecer(pedido, com: reconhecedor) { [weak self] parcial, acabou, falhou in
            Task { @MainActor in self?.receber(parcial, acabou: acabou, falhou: falhou, da: minha) }
        }
        esperarSilencio(Self.semFala)
    }

    private func receber(_ parcial: String?, acabou: Bool, falhou: Bool, da escuta: Int) {
        guard escuta == vez, modo == .noAparelho else { return }
        if let parcial, !parcial.isEmpty, parcial != texto {
            texto = parcial
            esperarSilencio(Self.pausa)
        }
        if falhou, texto.isEmpty {
            aparelhoFalhou = true
            falhar("Este iPhone não conseguiu reconhecer a fala. Toque no microfone de novo: a pergunta vai gravada ao servidor do carro.")
        } else if acabou || falhou {
            terminar()
        }
    }

    private func esperarSilencio(_ segundos: Double) {
        espera?.cancel()
        espera = Task { [weak self] in
            try? await Task.sleep(for: .seconds(segundos))
            if !Task.isCancelled { self?.terminar() }
        }
    }

    // MARK: gravado, para o servidor do carro

    private func gravar() throws {
        let arquivo = FileManager.default.temporaryDirectory.appending(path: "pergunta-\(UUID().uuidString).m4a")
        let gravador = try AVAudioRecorder(url: arquivo, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 16_000, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 32_000,
        ])
        gravador.isMeteringEnabled = true
        guard gravador.record(forDuration: Self.maximo) else { throw SemMicrofone() }
        (self.gravador, modo) = (gravador, .gravando)
        espera = Task { [weak self] in
            var (total, quieto) = (0.0, 0.0)
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard !Task.isCancelled, let self, let gravador = self.gravador else { return }
                gravador.updateMeters()
                total += 0.1
                if gravador.averagePower(forChannel: 0) > -35 { (self.ouviuVoz, quieto) = (true, 0) } else { quieto += 0.1 }
                if quieto >= (self.ouviuVoz ? Self.pausa : Self.semFala) || total >= Self.maximo - 0.5 { return self.terminar() }
            }
        }
    }

    // MARK: o sistema chama os blocos abaixo fora da tela principal, por isso nascem fora do MainActor

    private struct SemMicrofone: Error {}

    /// Nulo sem permissão ou sem pt-BR no próprio aparelho.
    private nonisolated static func reconhecedor() async -> sending SFSpeechRecognizer? {
        guard let r = SFSpeechRecognizer(locale: Locale(identifier: "pt-BR")), r.supportsOnDeviceRecognition else { return nil }
        let pode = await withCheckedContinuation { c in SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0 == .authorized) } }
        return pode && r.isAvailable ? r : nil
    }

    private nonisolated static func ligar(_ motor: AVAudioEngine, em pedido: SFSpeechAudioBufferRecognitionRequest) throws {
        nonisolated(unsafe) let pedido = pedido
        let formato = motor.inputNode.outputFormat(forBus: 0)
        guard formato.sampleRate > 0, formato.channelCount > 0 else { throw SemMicrofone() }
        motor.inputNode.installTap(onBus: 0, bufferSize: 1024, format: formato) { audio, _ in pedido.append(audio) }
        motor.prepare()
        do { try motor.start() } catch {
            motor.inputNode.removeTap(onBus: 0)
            throw error
        }
    }

    private nonisolated static func reconhecer(
        _ pedido: SFSpeechAudioBufferRecognitionRequest, com reconhecedor: SFSpeechRecognizer, avisar: @escaping @Sendable (String?, Bool, Bool) -> Void
    ) -> SFSpeechRecognitionTask {
        reconhecedor.recognitionTask(with: pedido) { resultado, erro in
            avisar(resultado?.bestTranscription.formattedString, resultado?.isFinal == true, erro != nil)
        }
    }
}
