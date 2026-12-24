import SwiftUI

struct InicioView: View {
    private enum Fase {
        case carregando
        case pronto(EstadoDoCarro)
        case falhou
    }

    let leitor: any LeitorDoCarro
    @State private var fase = Fase.carregando

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if leitor.ehExemplo { AvisoDeExemplo() }

                switch fase {
                case .carregando:
                    ProgressView("Consultando o carro")
                        .frame(maxWidth: .infinity)
                        .padding(.top, 80)
                case .pronto(let estado):
                    Cabecalho(estado: estado)
                    Autonomia(estado: estado)
                    Atalhos()
                    Informacoes(estado: estado)
                case .falhou:
                    Falha { Task { await carregar() } }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(Tema.fundo.ignoresSafeArea())
        .foregroundStyle(Tema.texto)
        .tint(Tema.acao)
        .task { await carregar() }
    }

    private func carregar() async {
        fase = .carregando
        do {
            fase = .pronto(try await leitor.lerEstado())
        } catch is CancellationError {
            return
        } catch {
            fase = .falhou
        }
    }
}

private struct AvisoDeExemplo: View {
    var body: some View {
        Label("Dados de exemplo, não são do seu carro", systemImage: "exclamationmark.triangle.fill")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Tema.atencao)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Tema.atencao.opacity(0.14), in: .rect(cornerRadius: 10))
            .accessibilityElement(children: .combine)
    }
}

private struct Cabecalho: View {
    let estado: EstadoDoCarro

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(estado.nome)
                .font(.largeTitle.bold())
                .accessibilityAddTraits(.isHeader)
            Text("\(estado.situacao), há \(estado.minutosNaSituacao) min")
                .font(.body)
                .foregroundStyle(Tema.secundario)
                .accessibilityLabel("\(estado.situacao), há \(estado.minutosNaSituacao) minutos")
        }
    }
}

private struct Autonomia: View {
    let estado: EstadoDoCarro
    @ScaledMetric(relativeTo: .largeTitle) private var tamanho = 76.0
    @ScaledMetric(relativeTo: .body) private var alturaDaBarra = 12.0

    private var nivel: Double { min(max(estado.nivelDoTanque, 0), 1) }
    private var porcentagem: Int { Int((nivel * 100).rounded()) }

    private var corDoNivel: Color {
        switch nivel {
        case ..<0.1: Tema.perigo
        case ..<0.25: Tema.atencao
        default: Tema.ok
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Autonomia")
                .font(.subheadline)
                .foregroundStyle(Tema.secundario)

            Text("\(Text("\(estado.autonomiaKm)").font(.system(size: tamanho, weight: .bold, design: .rounded))) \(Text("km").font(.title2.weight(.semibold)).foregroundStyle(Tema.secundario))")
                .lineLimit(1)
                .minimumScaleFactor(0.4)

            Capsule()
                .fill(Tema.trilho)
                .frame(height: alturaDaBarra)
                .overlay(alignment: .leading) {
                    GeometryReader { espaco in
                        Capsule()
                            .fill(corDoNivel)
                            .frame(width: espaco.size.width * nivel)
                    }
                }

            ViewThatFits(in: .horizontal) {
                HStack {
                    Text("Tanque \(porcentagem)%")
                    Spacer(minLength: 12)
                    Text(estado.combustivel.rawValue).foregroundStyle(Tema.secundario)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Tanque \(porcentagem)%")
                    Text(estado.combustivel.rawValue).foregroundStyle(Tema.secundario)
                }
            }
            .font(.subheadline.weight(.medium))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Autonomia de \(estado.autonomiaKm) quilômetros")
        .accessibilityValue("Tanque em \(porcentagem) por cento, \(estado.combustivel.rawValue.lowercased())")
    }
}

/// Ainda sem ação: por isso não são botões, nem para o toque nem para o VoiceOver.
private struct Atalhos: View {
    @Environment(\.dynamicTypeSize) private var tamanhoDoTexto
    @ScaledMetric(relativeTo: .title3) private var alturaDoIcone = 26.0

    private let itens = [
        (nome: "Casa", icone: "house.fill"),
        (nome: "Achar", icone: "location.magnifyingglass"),
        (nome: "Abasteci", icone: "fuelpump.fill"),
    ]

    var body: some View {
        let emColuna = tamanhoDoTexto >= .xxxLarge
        let disposicao = emColuna
            ? AnyLayout(VStackLayout(spacing: 10))
            : AnyLayout(HStackLayout(spacing: 10))

        disposicao {
            ForEach(itens, id: \.nome) { item in
                VStack(alignment: emColuna ? .leading : .center, spacing: 6) {
                    Image(systemName: item.icone)
                        .font(.title3)
                        .foregroundStyle(Tema.acao)
                        .frame(height: alturaDoIcone)
                    Text(item.nome).font(.subheadline.weight(.semibold))
                    Text("Em breve")
                        .font(.caption)
                        .foregroundStyle(Tema.secundario)
                }
                .padding(.horizontal, emColuna ? 16 : 6)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity, alignment: emColuna ? .leading : .center)
                .background(Tema.cartao, in: .rect(cornerRadius: 16))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(item.nome), em breve")
            }
        }
    }
}

private struct Informacoes: View {
    let estado: EstadoDoCarro

    private var corDaSaude: Color {
        switch estado.saude {
        case .ok: Tema.ok
        case .atencao: Tema.atencao
        case .perigo: Tema.perigo
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Linha(titulo: "Localização", detalhe: estado.local, icone: "mappin.and.ellipse")
            Divider().padding(.leading, 16)
            Linha(titulo: "Viagens", detalhe: estado.resumoDeViagens, icone: "road.lanes")
            Divider().padding(.leading, 16)
            Linha(titulo: "Combustível", detalhe: estado.resumoDeCombustivel, icone: "fuelpump")
            Divider().padding(.leading, 16)
            Linha(titulo: "Saúde do carro", detalhe: estado.resumoDeSaude, icone: "heart.fill", corDoIcone: corDaSaude)
        }
        .background(Tema.cartao, in: .rect(cornerRadius: 16))
    }
}

private struct Linha: View {
    let titulo: String
    let detalhe: String
    let icone: String
    var corDoIcone = Tema.secundario
    @Environment(\.dynamicTypeSize) private var tamanhoDoTexto
    @ScaledMetric(relativeTo: .body) private var larguraDoIcone = 26.0

    var body: some View {
        // Com texto muito grande, o ícone vai para cima e o título usa a largura toda.
        let disposicao = tamanhoDoTexto.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))

        disposicao {
            Image(systemName: icone)
                .foregroundStyle(corDoIcone)
                .frame(width: larguraDoIcone)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    Text(titulo).lineLimit(1)
                    Spacer(minLength: 12)
                    Text(detalhe).lineLimit(1).foregroundStyle(Tema.secundario)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(titulo)
                    Text(detalhe).foregroundStyle(Tema.secundario)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .font(.body)
        .padding(16)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(titulo)
        .accessibilityValue(detalhe)
    }
}

private struct Falha: View {
    let tentarDeNovo: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Não consegui consultar o carro").font(.headline)
            Text("Verifique a conexão e tente de novo.").foregroundStyle(Tema.secundario)
            Button("Tentar de novo", action: tentarDeNovo).buttonStyle(.bordered)
        }
        .padding(.top, 40)
    }
}
