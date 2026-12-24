import SceneKit
import SwiftUI

/// O carro da tela Início: formas básicas, com as medidas e cores do painel da central.
/// Só se move com o dedo. Parado, não é redesenhado, e por isso não há animação para o Reduzir Movimento desligar.
struct CarroView: View {
    let estado: EstadoDoCarro

    var body: some View {
        CarroEmCena(corDoTanque: estado.nivelDoTanque == nil ? nil : estado.corDoTanque)
            .aspectRatio(2, contentMode: .fit)
            .frame(maxWidth: .infinity, maxHeight: 216)
            .background(alignment: .bottom) {
                // Luz no chão, embaixo das rodas.
                Ellipse()
                    .fill(RadialGradient(colors: [Tema.secundario.opacity(0.28), .clear], center: .center, startRadius: 0, endRadius: 150))
                    .frame(width: 300, height: 56)
                    .padding(.bottom, 8)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isImage)
            .accessibilityLabel(estado.descricaoDoCarro)
    }
}

extension EstadoDoCarro {
    var corDoTanque: Color {
        switch nivelDoTanque ?? 1 {
        case ..<0.1: Tema.perigo
        case ..<0.25: Tema.atencao
        default: Tema.ok
        }
    }

    var descricaoDoCarro: String {
        guard let nivel = nivelDoTanque else { return "Desenho do carro" }
        return "Desenho do carro, tanque em \(Int((nivel * 100).rounded())) por cento"
    }
}

private struct CarroEmCena: UIViewRepresentable {
    let corDoTanque: Color?
    @Environment(\.colorScheme) private var tema

    func makeCoordinator() -> GiroDoCarro { GiroDoCarro() }

    func makeUIView(context: Context) -> SCNView {
        let vista = SCNView()
        vista.scene = context.coordinator.desenho.cena
        vista.pointOfView = context.coordinator.desenho.camera
        vista.backgroundColor = .clear
        vista.antialiasingMode = .multisampling4X
        vista.rendersContinuously = false
        let gesto = UIPanGestureRecognizer(target: context.coordinator, action: #selector(GiroDoCarro.arrastar))
        gesto.maximumNumberOfTouches = 1
        gesto.delegate = context.coordinator
        vista.addGestureRecognizer(gesto)
        return vista
    }

    func updateUIView(_ vista: SCNView, context: Context) {
        let tracos = UITraitCollection(userInterfaceStyle: tema == .dark ? .dark : .light)
        context.coordinator.desenho.marcarTanque(corDoTanque.map { UIColor($0).resolvedColor(with: tracos) })
    }
}

@MainActor
private final class GiroDoCarro: NSObject, UIGestureRecognizerDelegate {
    let desenho = DesenhoDoCarro()
    private var inicio = 0.0

    @objc func arrastar(_ gesto: UIPanGestureRecognizer) {
        if gesto.state == .began { inicio = desenho.angulo }
        desenho.angulo = inicio + gesto.translation(in: gesto.view).x * 0.6
    }

    /// Só o arrasto na horizontal gira o carro; na vertical, a tela rola.
    func gestureRecognizerShouldBegin(_ gesto: UIGestureRecognizer) -> Bool {
        guard let v = (gesto as? UIPanGestureRecognizer)?.velocity(in: gesto.view) else { return true }
        return abs(v.x) > abs(v.y)
    }

    func gestureRecognizer(_ gesto: UIGestureRecognizer, shouldBeRequiredToFailBy outro: UIGestureRecognizer) -> Bool {
        outro.view is UIScrollView
    }
}

/// Medidas de `carro3d`, em central/painel/painel3.html. Frente em +x; aqui o y cresce para cima.
@MainActor
final class DesenhoDoCarro {
    let cena = SCNScene()
    let carro = SCNNode()
    let camera = SCNNode()
    private(set) var tanque: SCNNode?
    private var corDoTanque: UIColor?

    /// Em graus.
    var angulo = -32.0 {
        didSet { girar() }
    }

    private func girar() { carro.eulerAngles.y = Float(angulo * .pi / 180) }

    init() {
        let claro = Self.cor(0xD5D9DF), medio = Self.cor(0xB9BEC6), escuro = Self.cor(0x9AA0A9), pneu = Self.cor(0x1B1D21)
        let vidro = Self.degrade(Self.cor(0x2A3340), Self.cor(0x10151C))

        caixa(300, 44, 128, em: (0, -10, 0), lado: medio, ponta: escuro, topo: claro)
        caixa(150, 40, 116, em: (-18, 32, 0), lado: vidro, ponta: vidro, topo: claro)
        for z in [44.0, -44] {
            caixa(2, 10, 26, em: (151, -2, z), cor: Self.cor(0xFFF7CC))
            caixa(2, 10, 24, em: (-151, -2, z), cor: Self.cor(0xFF3B30))
        }
        caixa(2, 8, 40, em: (151, -18, 0), cor: Self.cor(0x2B2F35))
        for z in [1.0, -1] {
            caixa(18, 10, 2, em: (40, 6, z * 65), cor: Self.cor(0x8D939C))
            for x in [96.0, -96] {
                disco(raio: 29, espessura: 12, em: (x, -30, z * 60), cor: pneu)
                disco(raio: 11, espessura: 2, em: (x, -30, z * 66), cor: Self.cor(0xC9CCD2))
            }
        }

        let inclinado = SCNNode()
        inclinado.eulerAngles.x = 16 * .pi / 180
        inclinado.addChildNode(carro)
        cena.rootNode.addChildNode(inclinado)

        camera.camera = SCNCamera()
        camera.camera?.zNear = 100
        camera.camera?.zFar = 2000
        // 220 unidades de altura a 900 de distância: na proporção 2 por 1, o carro cabe em qualquer ângulo.
        camera.camera?.fieldOfView = 2 * atan(110.0 / 900) * 180 / .pi
        camera.position = SCNVector3(0, -9, 900)
        cena.rootNode.addChildNode(camera)
        girar()
    }

    /// Sem leitura do tanque, não há ponto. Fica atrás da roda traseira, para não se misturar com o pneu.
    func marcarTanque(_ cor: UIColor?) {
        guard cor != corDoTanque else { return }
        corDoTanque = cor
        tanque?.removeFromParentNode()
        tanque = nil
        guard let cor else { return }
        let ponto = SCNNode()
        ponto.addChildNode(Self.disco(raio: 11, espessura: 2, em: (-128, 0, 65), cor: .white))
        ponto.addChildNode(Self.disco(raio: 8, espessura: 2, em: (-128, 0, 66), cor: cor))
        carro.addChildNode(ponto)
        tanque = ponto
    }

    private func caixa(_ x: Double, _ y: Double, _ z: Double, em p: (Double, Double, Double), lado: Any, ponta: Any, topo: Any) {
        let forma = SCNBox(width: x, height: y, length: z, chamferRadius: 0)
        // Ordem do SceneKit: +z, +x, -z, -x, cima, baixo.
        forma.materials = [lado, ponta, lado, ponta, topo, ponta].map(Self.material)
        let no = SCNNode(geometry: forma)
        no.position = SCNVector3(p.0, p.1, p.2)
        carro.addChildNode(no)
    }

    private func caixa(_ x: Double, _ y: Double, _ z: Double, em p: (Double, Double, Double), cor: UIColor) {
        caixa(x, y, z, em: p, lado: cor, ponta: cor, topo: cor)
    }

    private func disco(raio: Double, espessura: Double, em p: (Double, Double, Double), cor: UIColor) {
        carro.addChildNode(Self.disco(raio: raio, espessura: espessura, em: p, cor: cor))
    }

    private static func disco(raio: Double, espessura: Double, em p: (Double, Double, Double), cor: UIColor) -> SCNNode {
        let forma = SCNCylinder(radius: raio, height: espessura)
        forma.materials = [material(cor)]
        let no = SCNNode(geometry: forma)
        no.eulerAngles.x = .pi / 2
        no.position = SCNVector3(p.0, p.1, p.2)
        return no
    }

    /// Cor fixa por face, como na central: dispensa luzes.
    private static func material(_ conteudo: Any) -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents = conteudo
        return material
    }

    private static func cor(_ hex: UInt32) -> UIColor {
        UIColor(red: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }

    private static func degrade(_ cima: UIColor, _ baixo: UIColor) -> UIImage {
        let tamanho = CGSize(width: 4, height: 64)
        return UIGraphicsImageRenderer(size: tamanho).image { contexto in
            let cores = [cima.cgColor, baixo.cgColor] as CFArray
            guard let degrade = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: cores, locations: nil) else { return }
            contexto.cgContext.drawLinearGradient(degrade, start: .zero, end: CGPoint(x: 0, y: tamanho.height), options: [])
        }
    }
}
