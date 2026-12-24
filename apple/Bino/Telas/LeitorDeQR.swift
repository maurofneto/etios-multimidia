import AVFoundation
import SwiftUI

/// Câmera que lê um único QR Code e para.
struct LeitorDeQR: UIViewControllerRepresentable {
    let aoLer: @MainActor (String) -> Void
    let aoFalhar: @MainActor () -> Void

    enum Acesso { case liberado, negado, semCamera }

    /// Pede a permissão só na primeira vez que alguém toca em ler.
    static func pedirAcesso() async -> Acesso {
        guard AVCaptureDevice.default(for: .video) != nil else { return .semCamera }
        return await AVCaptureDevice.requestAccess(for: .video) ? .liberado : .negado
    }

    func makeUIViewController(context: Context) -> CameraDeQR { CameraDeQR(aoLer: aoLer, aoFalhar: aoFalhar) }
    func updateUIViewController(_ camera: CameraDeQR, context: Context) {}
    static func dismantleUIViewController(_ camera: CameraDeQR, coordinator: ()) { camera.parar() }
}

final class CameraDeQR: UIViewController, @preconcurrency AVCaptureMetadataOutputObjectsDelegate {
    /// Iniciar e parar bloqueiam, então rodam só nesta fila.
    private let fila = DispatchQueue(label: "camera-de-qr")
    private nonisolated(unsafe) let sessao = AVCaptureSession()
    private lazy var previa = AVCaptureVideoPreviewLayer(session: sessao)
    private let aoLer: @MainActor (String) -> Void
    private let aoFalhar: @MainActor () -> Void
    private var jaLeu = false

    init(aoLer: @escaping @MainActor (String) -> Void, aoFalhar: @escaping @MainActor () -> Void) {
        self.aoLer = aoLer
        self.aoFalhar = aoFalhar
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        view.isAccessibilityElement = true
        view.accessibilityLabel = "Câmera. Aponte para o QR Code do painel."

        let saida = AVCaptureMetadataOutput()
        guard let camera = AVCaptureDevice.default(for: .video), let entrada = try? AVCaptureDeviceInput(device: camera),
              sessao.canAddInput(entrada), sessao.canAddOutput(saida)
        else { return falhar() }
        sessao.addInput(entrada)
        sessao.addOutput(saida)
        guard saida.availableMetadataObjectTypes.contains(.qr) else { return falhar() }
        saida.setMetadataObjectsDelegate(self, queue: .main)
        saida.metadataObjectTypes = [.qr]
        previa.videoGravity = .resizeAspectFill
        view.layer.addSublayer(previa)
        fila.async { [self] in sessao.startRunning() }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previa.frame = view.bounds
        let angulo: CGFloat = switch view.window?.windowScene?.interfaceOrientation {
        case .landscapeRight: 0
        case .landscapeLeft: 180
        default: 90
        }
        if let conexao = previa.connection, conexao.isVideoRotationAngleSupported(angulo) { conexao.videoRotationAngle = angulo }
    }

    func parar() { fila.async { [self] in sessao.stopRunning() } }

    private func falhar() { DispatchQueue.main.async { [aoFalhar] in aoFalhar() } }

    func metadataOutput(_ saida: AVCaptureMetadataOutput, didOutput objetos: [AVMetadataObject], from conexao: AVCaptureConnection) {
        guard !jaLeu, let texto = objetos.lazy.compactMap({ ($0 as? AVMetadataMachineReadableCodeObject)?.stringValue }).first
        else { return }
        jaLeu = true
        parar()
        aoLer(texto)
    }
}
