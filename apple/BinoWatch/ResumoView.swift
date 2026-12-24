import SwiftUI

struct ResumoView: View {
    let resumo: ResumoParaWatch?
    @ScaledMetric(relativeTo: .largeTitle) private var tamanho = 46.0

    var body: some View {
        ScrollView {
            Group {
                if let resumo {
                    TimelineView(.periodic(from: .now, by: 30)) { relogio in
                        dados(resumo, agora: max(relogio.date, .now))
                    }
                    NavigationLink { BinoNoWatchView().id(resumo.perfil) } label: { Label("Bino", systemImage: "mic.fill").frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent)
                        .tint(Tema.botao)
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
        VStack(spacing: 6) {
            VStack(spacing: 0) {
                if let km = resumo.autonomiaKm {
                    Text("\(Textos.kmAproximado(km))").font(.system(size: tamanho, weight: .medium)).lineLimit(1).minimumScaleFactor(0.5)
                    Text("km").font(.body).foregroundStyle(Tema.secundario)
                } else {
                    Text("Sem dado").font(.headline).foregroundStyle(Tema.secundario)
                }
            }
            .padding(22)
            .frame(maxWidth: .infinity)
            .frame(height: 146)
            .background { Anel(nivel: resumo.nivelDoTanque) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(falado(resumo))

            if let nome = resumo.nome { Text(verbatim: nome).font(.headline).lineLimit(1) }
            Group {
                Text(resumo.nivelDoTanque.map { "Tanque \(Int(($0 * 100).rounded()))%" } ?? "Tanque sem dado").accessibilityHidden(true)
                if let leitura = resumo.leituraEm {
                    let idade = agora.timeIntervalSince(leitura)
                    Text("Leitura há \(Textos.idade(idade))").accessibilityLabel("Leitura há \(Textos.idade(idade, falada: true))")
                } else {
                    Text("Nenhuma leitura do carro")
                }
            }
            .font(.footnote)
            .foregroundStyle(Tema.secundario)
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 6)
    }

    private func falado(_ r: ResumoParaWatch) -> String {
        let km = r.autonomiaKm.map { "Autonomia de uns \(Textos.kmAproximado($0)) quilômetros" } ?? "Autonomia sem dado"
        return km + (r.nivelDoTanque.map { ", tanque em \(Int(($0 * 100).rounded())) por cento" } ?? ", tanque sem dado")
    }
}

/// O nível do tanque em volta da autonomia, aberto embaixo.
private struct Anel: View {
    let nivel: Double?

    var body: some View {
        ZStack {
            arco(1).foregroundStyle(Tema.trilho)
            if let nivel, nivel > 0 { arco(min(1, nivel)).foregroundStyle(nivel < 0.1 ? Tema.perigo : nivel < 0.25 ? Tema.atencao : Tema.texto) }
        }
        .padding(5)
        .aspectRatio(1, contentMode: .fit)
    }

    private func arco(_ parte: Double) -> some View {
        Circle().trim(from: 0, to: 0.75 * parte).stroke(style: .init(lineWidth: 9, lineCap: .round)).rotationEffect(.degrees(135))
    }
}
