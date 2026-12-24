import SwiftUI

struct ResumoView: View {
    let leitor: any LeitorDoCarro
    @State private var estado: EstadoDoCarro?
    @State private var falhou = false
    @ScaledMetric(relativeTo: .largeTitle) private var tamanho = 48.0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                if leitor.ehExemplo {
                    Label("Exemplo", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Tema.atencao)
                        .accessibilityLabel("Dados de exemplo, não são do seu carro")
                }
                if let estado {
                    resumo(estado)
                } else if falhou {
                    Text("Não consegui consultar o carro")
                    Button("Tentar de novo") { Task { await carregar() } }
                } else {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
        }
        .task { await carregar() }
    }

    @ViewBuilder
    private func resumo(_ estado: EstadoDoCarro) -> some View {
        let nivel = min(max(estado.nivelDoTanque, 0), 1)
        let porcentagem = Int((nivel * 100).rounded())

        Text("\(Text("\(estado.autonomiaKm)").font(.system(size: tamanho, weight: .bold, design: .rounded))) \(Text("km").font(.title3).foregroundStyle(Tema.secundario))")
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .accessibilityLabel("Autonomia de \(estado.autonomiaKm) quilômetros")

        ProgressView(value: nivel)
            .tint(nivel < 0.1 ? Tema.perigo : nivel < 0.25 ? Tema.atencao : Tema.ok)
            .accessibilityHidden(true)

        Text("Tanque \(porcentagem)%")
            .font(.body.weight(.medium))
            .accessibilityLabel("Tanque em \(porcentagem) por cento")

        Text("Atualizado há \(estado.minutosDesdeALeitura) min")
            .font(.footnote)
            .foregroundStyle(Tema.secundario)
            .accessibilityLabel("Atualizado há \(estado.minutosDesdeALeitura) minutos")
    }

    private func carregar() async {
        falhou = false
        do {
            estado = try await leitor.lerEstado()
        } catch is CancellationError {
            return
        } catch {
            falhou = true
        }
    }
}
