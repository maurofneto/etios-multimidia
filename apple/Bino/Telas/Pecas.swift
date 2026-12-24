import SwiftUI

/// Tela que também abre por cima de outra: ganha a barra e o botão de fechar.
struct Folha<Conteudo: View>: View {
    @ViewBuilder let conteudo: Conteudo
    @Environment(\.dismiss) private var fechar

    var body: some View {
        NavigationStack {
            conteudo.toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fechar") { fechar() } } }
        }
        .tint(Tema.acao)
    }
}

/// Rolagem com as margens, o fundo e a largura máxima de todas as telas.
struct Pagina<Conteudo: View>: View {
    var espaco = 24.0
    @ViewBuilder let conteudo: Conteudo

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: espaco) { conteudo }
                .padding(20)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
        }
        .background(Tema.fundo.ignoresSafeArea())
        .foregroundStyle(Tema.texto)
    }
}

/// Linhas juntas num cartão só.
struct Cartao<Conteudo: View>: View {
    @ViewBuilder let conteudo: Conteudo

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { conteudo }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Tema.cartao, in: .rect(cornerRadius: 16))
    }
}

/// Título, detalhe embaixo e, quando abre algo, a seta.
struct LinhaDoCartao: View {
    let titulo: String
    var detalhe: String?
    var ponto: Color?
    var acao: (() -> Void)?

    var body: some View {
        if let acao {
            Button(action: acao) { linha }.buttonStyle(.plain)
        } else {
            linha
        }
    }

    private var linha: some View {
        HStack(spacing: 12) {
            if let ponto { Circle().fill(ponto).frame(width: 9, height: 9).accessibilityHidden(true) }
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: titulo).fontWeight(.medium)
                if let detalhe { Text(verbatim: detalhe).font(.subheadline).foregroundStyle(Tema.secundario) }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 8)
            if acao != nil {
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Tema.secundario).accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(minHeight: 60)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// O número que manda na tela, com a unidade menor ao lado.
struct NumeroGrande: View {
    let valor: String
    let unidade: String
    @ScaledMetric private var tamanho: Double

    init(valor: String, unidade: String = "", base: Double = 52) {
        (self.valor, self.unidade) = (valor, unidade)
        _tamanho = ScaledMetric(wrappedValue: base, relativeTo: .largeTitle)
    }

    var body: some View {
        Text("\(Text(verbatim: valor).font(.system(size: tamanho, weight: .semibold)).tracking(-1.5)) \(Text(verbatim: unidade).font(.title3).foregroundStyle(Tema.secundario))")
            .lineLimit(1)
            .minimumScaleFactor(0.4)
    }
}

/// Até três números lado a lado num cartão. Com texto muito grande, um embaixo do outro.
struct Numeros: View {
    struct Item { let valor: String?, rotulo: String }
    let itens: [Item]
    @Environment(\.dynamicTypeSize) private var tamanhoDoTexto

    init(_ itens: (String?, String)...) { self.itens = itens.map { Item(valor: $0.0, rotulo: $0.1) } }

    var body: some View {
        let jeito = tamanhoDoTexto.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14)) : AnyLayout(HStackLayout(alignment: .top, spacing: 10))
        jeito {
            ForEach(itens, id: \.rotulo) { i in
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: i.valor ?? "–").font(.title2.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                    Text(verbatim: i.rotulo).font(.footnote).foregroundStyle(Tema.secundario)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(i.rotulo): \(i.valor ?? Textos.semDado)")
            }
        }
        .padding(16)
        .background(Tema.cartao, in: .rect(cornerRadius: 16))
    }
}

struct Barrinha: View {
    /// De 0 a 1.
    let parte: Double
    let cor: Color

    var body: some View {
        Capsule().fill(Tema.trilho).frame(height: 6)
            .overlay { GeometryReader { g in Capsule().fill(cor).frame(width: g.size.width * min(1, max(0.02, parte))) } }
            .accessibilityHidden(true)
    }
}

/// Um tanque que esvazia de cima para baixo, com a marca da reserva.
struct TanqueDesenhado: View {
    let estado: EstadoDoCarro
    let altura: Double

    private struct Nivel: Shape {
        let parte: Double
        func path(in r: CGRect) -> Path {
            let y = r.maxY - r.height * parte, onda = parte > 0.02 && parte < 0.98 ? r.height * 0.03 : 0
            return Path { p in
                p.move(to: .init(x: r.minX, y: y))
                p.addCurve(to: .init(x: r.maxX, y: y), control1: .init(x: r.midX * 0.8, y: y - onda * 2), control2: .init(x: r.midX * 1.2, y: y + onda * 2))
                p.addLine(to: .init(x: r.maxX, y: r.maxY))
                p.addLine(to: .init(x: r.minX, y: r.maxY))
            }
        }
    }

    private var cor: Color {
        switch estado.nivelDoTanque ?? 1 {
        case ..<0.1: Tema.perigo
        case ..<0.25: Tema.atencao
        default: Tema.texto
        }
    }

    var body: some View {
        let corpo = altura * 0.88, largura = corpo * 0.7, forma = RoundedRectangle(cornerRadius: corpo * 0.14)
        VStack(spacing: altura * 0.02) {
            RoundedRectangle(cornerRadius: altura * 0.025).fill(Tema.secundario).frame(width: largura * 0.46, height: altura * 0.08)
            ZStack {
                Tema.trilho
                if let nivel = estado.nivelDoTanque { Nivel(parte: nivel).fill(cor) }
                if altura > 100, let reserva = estado.marcaDaReserva {
                    Path { $0.move(to: .init(x: 0, y: corpo * (1 - reserva))); $0.addLine(to: .init(x: largura, y: corpo * (1 - reserva))) }
                        .stroke(Tema.atencao, style: .init(lineWidth: 2, dash: [6, 5]))
                }
            }
            .frame(width: largura, height: corpo)
            .clipShape(forma)
            .overlay { forma.stroke(Tema.secundario, lineWidth: max(1.5, altura * 0.018)) }
        }
        .accessibilityHidden(true)
    }
}

extension EstadoDoCarro {
    var textoDoNivel: String? { nivelDoTanque.map { "\(Int(($0 * 100).rounded()))%" } }

    /// Estimativa: o que rodaria com o tanque cheio, sem contar a reserva, como na conta da autonomia.
    var autonomiaCheio: Double? {
        guard let capacidadeDoTanque, let reservaDoTanque, let kmPorLitro, capacidadeDoTanque > reservaDoTanque, kmPorLitro > 0 else { return nil }
        return (capacidadeDoTanque - reservaDoTanque) * kmPorLitro
    }

    var notaDaAutonomia: String? {
        autonomiaKm != nil && autonomiaSemConsumoMedido ? "Estimativa inicial, ainda sem consumo medido" : textoDaFaixa
    }
}

struct TanqueNoInicio: View {
    let estado: EstadoDoCarro

    var body: some View {
        HStack(spacing: 18) {
            VStack(spacing: 6) {
                TanqueDesenhado(estado: estado, altura: 72)
                Text(estado.textoDoNivel ?? "–")
                    .font(.headline)
                    .monospacedDigit()
                    .accessibilityLabel(estado.textoDoNivel.map { "Tanque em \($0)" } ?? "Tanque sem dado")
            }
            VStack(alignment: .leading, spacing: 8) {
                if let km = estado.autonomiaKm {
                    NumeroGrande(valor: "\(Textos.kmAproximado(km))", unidade: "km restantes")
                        .accessibilityLabel("Uns \(Textos.kmAproximado(km)) quilômetros restantes")
                } else {
                    Text("Autonomia sem dado").font(.title3).foregroundStyle(Tema.secundario)
                }
                if let nivel = estado.nivelDoTanque { Barrinha(parte: nivel, cor: estado.corDaBarraDoTanque) }
                if let nota = estado.notaDaAutonomia { Text(nota).font(.footnote).foregroundStyle(Tema.secundario).multilineTextAlignment(.leading) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .background(Tema.cartao, in: .rect(cornerRadius: 16))
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

extension EstadoDoCarro {
    var corDaBarraDoTanque: Color { (nivelDoTanque ?? 1) < 0.1 ? Tema.perigo : Tema.texto }
}

struct Divisor: View {
    var body: some View { Rectangle().fill(Tema.trilho).frame(height: 1).padding(.leading, 16) }
}

/// O que aconteceu com o último comando enviado.
struct AndamentoDoComando: View {
    let modelo: ModeloDeComandos

    private var texto: String? {
        guard let ultimo = modelo.ultimo else { return nil }
        let resultado: String? = switch ultimo.envio {
        case .parado: nil
        case .enviando: "Enviando"
        case .aguardando: ComandoEnviado.Estado.aguardando.texto
        case .terminou(let estado): estado.texto
        case .problema(let mensagem): mensagem
        }
        return resultado.map { "\(ultimo.cmd.nome). \($0)" }
    }

    var body: some View {
        Group { if let texto { Text(texto).font(.subheadline).foregroundStyle(Tema.secundario).frame(maxWidth: .infinity, alignment: .leading) } }
            .onChange(of: texto) { _, novo in if let novo { AccessibilityNotification.Announcement(novo).post() } }
    }
}

extension View {
    /// Nenhum comando sai sem este segundo toque.
    func confirmarComando(_ comando: Binding<Comando?>, enviar: @escaping (Comando) -> Void) -> some View {
        confirmationDialog(
            comando.wrappedValue?.nome ?? "", isPresented: Binding { comando.wrappedValue != nil } set: { if !$0 { comando.wrappedValue = nil } },
            titleVisibility: .visible, presenting: comando.wrappedValue
        ) { cmd in
            Button("Enviar para a central") { enviar(cmd) }
            Button("Cancelar", role: .cancel) {}
        } message: { _ in
            Text("Aparece na tela do carro e só vale depois do toque em Fazer. O pedido vence em 30 segundos.")
        }
    }
}
