import SwiftUI

enum Aba: Hashable { case inicio, mapa, viagens, carro, ajustes }

/// Telas que abrem a partir do Início e do Carro.
enum TelaDoCarro: Hashable { case tanque, direcao, saude, central }

/// Onde a pessoa está. O Bino e os atalhos mudam por aqui.
@MainActor @Observable
final class Navegacao {
    enum Folha: Hashable, Identifiable {
        case destino, registrar
        /// Já com a busca feita. Nada vai para o carro sem o toque de enviar.
        case destinoPara(String)

        var id: Self { self }
    }

    var aba = Aba.inicio
    var noInicio: [TelaDoCarro] = []
    var noCarro: [TelaDoCarro] = []
    var bino = false
    var folha: Folha?

    /// Tocar de novo na aba aberta volta ao começo dela.
    func escolher(_ nova: Aba) {
        if aba == nova {
            if nova == .inicio { noInicio = [] }
            if nova == .carro { noCarro = [] }
        }
        aba = nova
    }

    func abrirNoCarro(_ tela: TelaDoCarro) { (aba, noCarro) = (.carro, [tela]) }
}

struct PrincipalView: View {
    let modelo: ModeloDoInicio
    let conectar: () -> Void
    @Environment(\.scenePhase) private var fase
    @State var navegacao = Navegacao()
    @State private var comTeclado = false

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $navegacao.aba) {
                Group {
                    InicioView(modelo: modelo, navegacao: navegacao, conectar: conectar).tag(Aba.inicio)
                    MapaView(modelo: modelo, conectar: conectar).tag(Aba.mapa)
                    ViagensView(modelo: modelo).tag(Aba.viagens)
                    GaragemView(modelo: modelo, navegacao: navegacao).tag(Aba.carro)
                    NavigationStack { AjustesView(modelo: modelo, conectar: conectar) }.tag(Aba.ajustes)
                }
                .toolbar(.hidden, for: .tabBar)
            }
            if !comTeclado { Barra(navegacao: navegacao, perguntar: perguntar) }
        }
        .background(Tema.fundo.ignoresSafeArea())
        .tint(Tema.acao)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in comTeclado = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in comTeclado = false }
        .fullScreenCover(isPresented: $navegacao.bino) {
            if let conversa = modelo.conversa { BinoView(modelo: modelo, conversa: conversa, navegacao: navegacao) }
        }
        .sheet(item: $navegacao.folha) { folha in
            switch folha {
            case .destino: if let destinos = modelo.destinos { EnviarDestinoView(modelo: destinos, acessoRecusado: modelo.erro == .recusado, rota: modelo.agora?.rota(em: .now)) }
            case .destinoPara(let local):
                if let destinos = modelo.destinos { EnviarDestinoView(modelo: destinos, acessoRecusado: modelo.erro == .recusado, pedido: .busca(local), rota: modelo.agora?.rota(em: .now)) }
            case .registrar: RegistrarAbastecimentoView(modelo: modelo.abastecimentos, rascunho: .init(combustivel: modelo.abastecimentos.combustivelRecente ?? modelo.estado?.combustivel))
            }
        }
        // Fica aqui para valer em todas as abas.
        .task(id: fase) {
            guard fase == .active else { return }
            var completo = true
            while !Task.isCancelled {
                await modelo.atualizar(completo: completo)
                await modelo.atualizarAgora()
                completo = false
                // O painel manda o andamento a cada 15 s.
                let mudaDepressa = modelo.naEstrada(em: .now) || modelo.agora?.rota(em: .now) != nil || modelo.agora?.musica(em: .now) != nil
                try? await Task.sleep(for: .seconds(mudaDepressa ? 15 : 30))
            }
        }
    }

    private func perguntar() {
        if modelo.conversa == nil { conectar() } else { navegacao.bino = true }
    }
}

/// O Bino fica no meio, maior que os outros. Ajustes abre pelo botão com a inicial, no Início.
private struct Barra: View {
    let navegacao: Navegacao
    let perguntar: () -> Void

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            aba(.inicio, "Início", "location.fill")
            aba(.mapa, "Mapa", "map.fill")
            Button(action: perguntar) {
                Image(systemName: "mic.fill")
                    .font(.title2)
                    .foregroundStyle(.white)
                    .frame(width: 64, height: 64)
                    .background(Tema.botao, in: .circle)
            }
            .buttonStyle(.plain)
            .offset(y: -8)
            .frame(maxWidth: .infinity)
            .accessibilityLabel("Bino")
            .accessibilityHint("Abre a conversa")
            aba(.viagens, "Viagens", "chart.bar.fill")
            aba(.carro, "Carro", "car.fill")
        }
        .padding(.horizontal, 8)
        .frame(height: 60, alignment: .bottom)
        .background(alignment: .top) { Rectangle().fill(Tema.trilho).frame(height: 1) }
        .background(Tema.fundo.ignoresSafeArea())
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private func aba(_ qual: Aba, _ nome: String, _ icone: String) -> some View {
        let escolhida = navegacao.aba == qual
        return Button { navegacao.escolher(qual) } label: {
            VStack(spacing: 4) {
                Image(systemName: icone).font(.system(size: 21)).frame(height: 26)
                Text(nome).font(.caption2.weight(.medium))
            }
            .foregroundStyle(escolhida ? Tema.texto : Tema.secundario)
            .frame(maxWidth: .infinity, minHeight: 52)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(escolhida ? .isSelected : [])
        .accessibilityShowsLargeContentViewer { Label(nome, systemImage: icone) }
    }
}

extension View {
    func telasDoCarro(_ modelo: ModeloDoInicio, _ navegacao: Navegacao) -> some View {
        navigationDestination(for: TelaDoCarro.self) { tela in
            switch tela {
            case .tanque:
                AbastecimentoView(modelo: modelo.abastecimentos, estado: modelo.estado, acessoRecusado: modelo.erro == .recusado, soMeus: modelo.soMeus)
            case .direcao:
                if let direcao = modelo.direcao {
                    DirecaoView(modelo: direcao, acessoRecusado: modelo.erro == .recusado, soMeus: modelo.soMeus, eu: modelo.perfil?.nomeLimpo)
                } else {
                    SemLigacao(titulo: "Direção")
                }
            case .saude: SaudeView(modelo: modelo, navegacao: navegacao)
            case .central:
                if let comandos = modelo.comandos { TelaDoCarroView(modelo: comandos) } else { SemLigacao(titulo: "Tela do carro") }
            }
        }
    }
}

/// No exemplo não há painel para consultar.
struct SemLigacao: View {
    let titulo: String

    var body: some View {
        ContentUnavailableView("Conecte ao carro", systemImage: "car", description: Text("Esta parte precisa da ligação com o painel."))
            .background(Tema.fundo.ignoresSafeArea())
            .navigationTitle(titulo)
            .navigationBarTitleDisplayMode(.inline)
    }
}
