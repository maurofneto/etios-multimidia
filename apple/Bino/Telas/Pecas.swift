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

struct Divisor: View {
    var body: some View { Rectangle().fill(Tema.trilho).frame(height: 1).padding(.leading, 16) }
}

/// Autonomia grande, porcentagem e a barra com a marca da reserva.
struct TanqueGrande: View {
    let estado: EstadoDoCarro
    @ScaledMetric(relativeTo: .largeTitle) private var tamanho = 52.0

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                if let km = estado.autonomiaKm {
                    Text("\(Text("\(Textos.kmAproximado(km))").font(.system(size: tamanho, weight: .medium)).tracking(-1.5)) \(Text("km de autonomia").font(.title3).foregroundStyle(Tema.secundario))")
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                        .accessibilityLabel("Uns \(Textos.kmAproximado(km)) quilômetros de autonomia")
                } else {
                    Text("Autonomia sem dado").font(.title2).foregroundStyle(Tema.secundario)
                }
                Spacer(minLength: 8)
                if let nivel = estado.nivelDoTanque {
                    Text("\(Int((nivel * 100).rounded()))%")
                        .font(.title3)
                        .foregroundStyle(Tema.secundario)
                        .accessibilityLabel("Tanque em \(Int((nivel * 100).rounded())) por cento")
                }
            }
            if let nivel = estado.nivelDoTanque {
                Capsule().fill(Tema.trilho).frame(height: 6)
                    .overlay {
                        GeometryReader { g in
                            Capsule().fill(nivel < 0.1 ? Tema.perigo : Tema.texto).frame(width: g.size.width * nivel)
                            if let marca = estado.marcaDaReserva {
                                RoundedRectangle(cornerRadius: 1).fill(Tema.atencao).frame(width: 3, height: 12).offset(x: g.size.width * marca - 1.5, y: -3)
                            }
                        }
                    }
                    .accessibilityHidden(true)
            }
            if let nota { Text(nota).font(.subheadline).foregroundStyle(Tema.secundario).multilineTextAlignment(.leading) }
        }
    }

    private var nota: String? {
        if estado.autonomiaKm != nil, estado.autonomiaSemConsumoMedido { return "Estimativa inicial, ainda sem consumo medido" }
        let partes = [estado.textoDaFaixa, estado.nivelDoTanque == nil ? "Tanque sem dado" : estado.tanqueEstimado ? "Nível do tanque estimado" : nil].compactMap(\.self)
        return partes.isEmpty ? nil : partes.joined(separator: ". ")
    }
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
