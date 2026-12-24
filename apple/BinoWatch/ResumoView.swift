import SwiftUI

struct ResumoView: View {
    let resumo: ResumoParaWatch?
    @ScaledMetric(relativeTo: .largeTitle) private var tamanho = 48.0

    var body: some View {
        ScrollView {
            Group {
                if let resumo {
                    TimelineView(.periodic(from: .now, by: 30)) { relogio in
                        dados(resumo, agora: max(relogio.date, .now))
                    }
                    NavigationLink { BinoNoWatchView().id(resumo.perfil) } label: { Label("Bino", systemImage: "bubble.left.and.text.bubble.right.fill") }
                        .accessibilityLabel("Perguntar ao Bino")
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        Image(systemName: "iphone")
                            .font(.title2)
                            .foregroundStyle(Tema.acao)
                            .accessibilityHidden(true)
                        Text("Abra o Bino no iPhone").font(.headline)
                        Text("Ligue o app ao carro para ver a autonomia aqui.")
                            .font(.footnote)
                            .foregroundStyle(Tema.secundario)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
        }
    }

    private func dados(_ resumo: ResumoParaWatch, agora: Date) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let nome = resumo.nome {
                Text(nome).font(.headline).foregroundStyle(Tema.acao).lineLimit(1)
            }
            if let km = resumo.autonomiaKm {
                Text("\(pequeno("uns")) \(Text("\(Textos.kmAproximado(km))").font(.system(size: tamanho, weight: .bold, design: .rounded))) \(pequeno("km"))")
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .accessibilityLabel("Autonomia de uns \(Textos.kmAproximado(km)) quilômetros")
            } else {
                Text("Autonomia sem dado").font(.headline)
            }

            if let nivel = resumo.nivelDoTanque {
                let porcentagem = Int((nivel * 100).rounded())
                ProgressView(value: min(max(nivel, 0), 1))
                    .tint(nivel < 0.1 ? Tema.perigo : nivel < 0.25 ? Tema.atencao : Tema.ok)
                    .accessibilityHidden(true)
                Text("Tanque \(porcentagem)%")
                    .font(.body.weight(.medium))
                    .accessibilityLabel("Tanque em \(porcentagem) por cento")
            } else {
                Text("Tanque sem dado").font(.body.weight(.medium))
            }

            Group {
                if let leitura = resumo.leituraEm {
                    let idade = agora.timeIntervalSince(leitura)
                    Text("Leitura há \(Textos.idade(idade))")
                        .accessibilityLabel("Leitura há \(Textos.idade(idade, falada: true))")
                } else {
                    Text("Nenhuma leitura do carro")
                }
            }
            .font(.footnote)
            .foregroundStyle(Tema.secundario)
        }
    }

    private func pequeno(_ texto: String) -> Text {
        Text(texto).font(.title3).foregroundStyle(Tema.secundario)
    }
}
