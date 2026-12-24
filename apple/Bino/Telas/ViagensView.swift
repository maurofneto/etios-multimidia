import SwiftUI

/// A aba Viagens: a semana em barras e as viagens do dia escolhido.
struct ViagensView: View {
    let modelo: ModeloDoInicio
    @State private var escolhido: Date?
    @State private var caminho: [TelaDoCarro] = []

    /// O painel manda no máximo 30 viagens.
    private static let limite = 30

    var body: some View {
        NavigationStack(path: $caminho) {
            Pagina {
                if let erro = modelo.erro {
                    Aviso(texto: erro.mensagem, cor: Tema.perigo)
                }
                if modelo.modo == .exemplo { Aviso(texto: "Dados de exemplo, não são do seu carro", cor: Tema.atencao) }
                if let estado = modelo.estado, let dias = estado.dias(ate: .now) {
                    semana(estado, dias)
                    viagensDoDia(estado, escolhido ?? dias.last { $0.km > 0 }?.dia ?? dias[dias.count - 1].dia)
                } else if modelo.estado != nil {
                    Text("Viagens sem dado.").foregroundStyle(Tema.secundario)
                } else if modelo.erro == nil {
                    ProgressView("Consultando o carro").frame(maxWidth: .infinity).padding(.top, 80)
                }
                Cartao { LinhaDoCartao(titulo: "Direção", detalhe: "Freadas, arrancadas e o mapa de cada viagem") { caminho.append(.direcao) } }
            }
            .refreshable { await Task { await modelo.atualizar(completo: true) }.value }
            .navigationTitle("Viagens")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: TelaDoCarro.self) { _ in
                if let direcao = modelo.direcao {
                    DirecaoView(modelo: direcao, acessoRecusado: modelo.erro == .recusado, soMeus: modelo.soMeus, eu: modelo.perfil?.nomeLimpo)
                } else {
                    SemLigacao(titulo: "Direção")
                }
            }
        }
    }

    @ViewBuilder private func semana(_ estado: EstadoDoCarro, _ dias: [(dia: Date, km: Double)]) -> some View {
        let total = dias.reduce(0) { $0 + $1.km }, maior = max(1, dias.map(\.km).max() ?? 1)
        let marcado = escolhido ?? dias.last { $0.km > 0 }?.dia ?? dias[dias.count - 1].dia
        VStack(alignment: .leading, spacing: 6) {
            Text("\(Textos.numero(total)) km \(modelo.soMeus ? "seus " : "")em 7 dias").font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
            if let viagens = estado.viagens, viagens.count >= Self.limite, let primeira = viagens.map(\.inicio).min(), primeira > dias[0].dia {
                Text("Só as \(Self.limite) viagens mais recentes.").font(.subheadline).foregroundStyle(Tema.secundario)
            }
        }
        HStack(alignment: .bottom, spacing: 8) {
            ForEach(dias, id: \.dia) { d in
                let ativo = d.dia == marcado
                Button { escolhido = d.dia } label: {
                    VStack(spacing: 6) {
                        Text(d.km > 0 ? Textos.numero(d.km) : " ").font(.caption2).foregroundStyle(ativo ? Tema.texto : Tema.secundario)
                        RoundedRectangle(cornerRadius: 6)
                            .fill(ativo ? Tema.acao : Tema.trilho)
                            .frame(height: d.km > 0 ? max(8, 120 * d.km / maior) : 4)
                        Text(Textos.diaDaSemana(d.dia)).font(.caption).foregroundStyle(ativo ? Tema.texto : Tema.secundario)
                    }
                    .frame(maxWidth: .infinity, minHeight: 170, alignment: .bottom)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(Textos.dia(d.dia)), \(Textos.numero(d.km)) quilômetros")
                .accessibilityAddTraits(ativo ? .isSelected : [])
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func viagensDoDia(_ estado: EstadoDoCarro, _ dia: Date) -> some View {
        let doDia = (estado.viagens ?? []).filter { Calendar.current.isDate($0.inicio, inSameDayAs: dia) }.sorted { $0.inicio > $1.inicio }
        return VStack(alignment: .leading, spacing: 10) {
            Text(Textos.dia(dia)).font(.headline).accessibilityAddTraits(.isHeader)
            if doDia.isEmpty {
                Text("O carro ficou parado neste dia.").foregroundStyle(Tema.secundario)
            } else {
                Cartao {
                    ForEach(Array(doDia.enumerated()), id: \.offset) { i, v in
                        if i > 0 { Divisor() }
                        ViagemDoDia(viagem: v)
                    }
                }
            }
        }
    }
}

private struct ViagemDoDia: View {
    let viagem: EstadoDoCarro.Viagem

    private var horario: String { [viagem.inicio, viagem.fim].compactMap(\.self).map(Textos.hora).joined(separator: " às ") }
    private var numeros: String {
        [viagem.velocidadeMedia.map { "\(Textos.numero($0)) km/h de média" }, viagem.kmPorLitro.map { "\(Textos.numero($0, casas: 1)) km/l" }, viagem.custo.map(Textos.reais)]
            .compactMap(\.self).joined(separator: ", ")
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: viagem.destino ?? horario).fontWeight(.medium)
                if viagem.destino != nil { Text(horario).font(.subheadline).foregroundStyle(Tema.secundario) }
                if !numeros.isEmpty { Text(numeros).font(.subheadline).foregroundStyle(Tema.secundario) }
            }
            Spacer(minLength: 12)
            Text("\(Textos.numero(viagem.km, casas: 1)) km")
        }
        .padding(16)
        .accessibilityElement(children: .combine)
    }
}
