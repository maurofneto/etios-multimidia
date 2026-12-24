import SwiftUI

/// Sem ligação salva, o app abre nas boas-vindas. O exemplo só aparece para quem pede.
struct RaizView: View {
    let modelo: ModeloDoInicio
    @State private var vendoExemplo = false
    @State private var conectando = false
    @AppStorage(Aparencia.chave) private var aparencia = Aparencia.escuro

    var body: some View {
        Group {
            if modelo.modo == .exemplo, !vendoExemplo {
                BoasVindasView(conectar: { conectando = true }, verExemplo: { vendoExemplo = true })
            } else {
                PrincipalView(modelo: modelo, conectar: { conectando = true })
            }
        }
        .preferredColorScheme(aparencia == .claro ? .light : .dark)
        // Fica aqui, e não nas telas acima, para continuar aberta quando a ligação troca uma pela outra.
        .sheet(isPresented: $conectando) { ConectarView(modelo: modelo) }
        .onChange(of: modelo.modo) { if modelo.modo != .exemplo { vendoExemplo = false } }
    }
}

private struct BoasVindasView: View {
    let conectar: () -> Void
    let verExemplo: () -> Void
    @ScaledMetric(relativeTo: .largeTitle) private var icone = 72.0

    var body: some View {
        GeometryReader { tela in
            ScrollView {
                VStack(spacing: 16) {
                    Spacer(minLength: 24)
                    Image(systemName: "car.fill")
                        .font(.system(size: min(icone, 120)))
                        .foregroundStyle(Tema.acao)
                        .accessibilityHidden(true)
                    Text("Bem-vindo ao Bino")
                        .font(.largeTitle.bold())
                        .accessibilityAddTraits(.isHeader)
                    Text("Veja a autonomia, o tanque e a manutenção do seu carro.")
                        .foregroundStyle(Tema.secundario)
                    Spacer(minLength: 24)
                    BotaoPrincipal(titulo: "Conectar ao carro", acao: conectar)
                    Button("Ver exemplo", action: verExemplo)
                        .font(.subheadline)
                        .foregroundStyle(Tema.acao)
                        .frame(minHeight: 44)
                }
                .multilineTextAlignment(.center)
                .padding(24)
                .frame(maxWidth: 480)
                .frame(maxWidth: .infinity, minHeight: tela.size.height)
            }
        }
        .background(Tema.fundo.ignoresSafeArea())
        .foregroundStyle(Tema.texto)
    }
}

struct BotaoPrincipal: View {
    let titulo: String
    var ocupado = false
    var textoOcupado = "Conectando"
    let acao: () -> Void
    @Environment(\.isEnabled) private var ativo

    var body: some View {
        Button(action: acao) {
            Group {
                if ocupado { ProgressView().accessibilityLabel(textoOcupado) } else { Text(titulo) }
            }
            .font(.headline)
            .foregroundStyle(ativo ? .white : Tema.secundario)
            .frame(maxWidth: .infinity, minHeight: 34)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .tint(Tema.botao)
        .controlSize(.large)
    }
}
