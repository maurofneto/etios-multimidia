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
                    atual(estado)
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
            NumeroGrande(valor: Textos.numero(total), unidade: "km \(modelo.soMeus ? "seus " : "")em 7 dias").accessibilityAddTraits(.isHeader)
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

    /// O mesmo cartão do Início.
    private func atual(_ estado: EstadoDoCarro) -> some View {
        TimelineView(.periodic(from: .now, by: 15)) { relogio in
            let agora = max(relogio.date, .now), rota = modelo.agora?.rota(em: agora), viagem = estado.viagemAtual(em: agora)
            if modelo.naEstrada(em: agora), rota != nil || viagem != nil {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Agora").font(.headline).accessibilityAddTraits(.isHeader)
                    if let rota { CartaoDoPercurso(rota: rota, agora: agora) } else if let viagem { CartaoDaViagemAtual(viagem: viagem, leitura: estado.leituraEm ?? agora) }
                }
            }
        }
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
                        NavigationLink { DetalheDaViagem(viagem: v, direcao: modelo.direcao) } label: { ViagemDoDia(viagem: v) }.buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

private struct ViagemDoDia: View {
    let viagem: EstadoDoCarro.Viagem

    private var numeros: String {
        [viagem.velocidadeMedia.map { "\(Textos.numero($0)) km/h de média" }, viagem.kmPorLitro.map { "\(Textos.numero($0, casas: 1)) km/l" }, viagem.custo.map(Textos.reais)]
            .compactMap(\.self).joined(separator: ", ")
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: viagem.destino ?? viagem.horario).fontWeight(.medium)
                if viagem.destino != nil { Text(viagem.horario).font(.subheadline).foregroundStyle(Tema.secundario) }
                if !numeros.isEmpty { Text(numeros).font(.subheadline).foregroundStyle(Tema.secundario) }
            }
            Spacer(minLength: 12)
            Text("\(Textos.numero(viagem.km, casas: 1)) km").font(.title3.weight(.medium)).monospacedDigit()
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Tema.secundario).accessibilityHidden(true)
        }
        .padding(16)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

private extension EstadoDoCarro.Viagem {
    var horario: String { [inicio, fim].compactMap(\.self).map(Textos.hora).joined(separator: " às ") }
}

/// Uma viagem inteira. A parte de direção só aparece quando a central mediu essa viagem.
private struct DetalheDaViagem: View {
    let viagem: EstadoDoCarro.Viagem
    let direcao: ModeloDaDirecao?

    var body: some View {
        let medida = direcao?.dados?.viagem(de: viagem)
        Pagina(espaco: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(medida?.jeito.map { "Direção \($0.lowercased())" } ?? viagem.destino ?? "\(Textos.numero(viagem.km, casas: 1)) km").font(.largeTitle.weight(.bold))
                Text(verbatim: "\(Textos.dia(viagem.inicio)), \(viagem.horario)\(viagem.destino.map { ", para \($0)" } ?? "")").foregroundStyle(Tema.secundario)
            }
            .accessibilityElement(children: .combine)
            Numeros(
                (Textos.numero(viagem.km, casas: 1), "km"),
                (viagem.fim.map { Textos.duracao($0.timeIntervalSince(viagem.inicio)) }, "de viagem"),
                (viagem.velocidadeMedia.map { Textos.numero($0) }, "km/h de média")
            )
            Numeros(
                (viagem.kmPorLitro.map { Textos.numero($0, casas: 1) }, "km por litro"),
                (viagem.custo.map(Textos.reais), "de combustível"),
                (viagem.velocidadeMaxima.map { Textos.numero($0) }, "km/h no máximo")
            )
            if let medida {
                Bloco(titulo: "Freadas e arrancadas") {
                    Text(medida.resumo)
                    if let eventos = medida.eventos, !eventos.isEmpty { LinhaDosEventos(viagem: medida, eventos: eventos) }
                    ForEach(medida.detalhes, id: \.self) { Text($0).font(.subheadline).foregroundStyle(Tema.secundario) }
                }
                MapaDosEventos(viagem: medida)
            } else if direcao?.dados != nil {
                Text("Sem medida de direção nesta viagem.").font(.subheadline).foregroundStyle(Tema.secundario)
            }
        }
        .task { if direcao?.dados == nil { await direcao?.atualizar() } }
        .navigationTitle("Viagem")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Em que momento da viagem foi cada freada ou arrancada.
private struct LinhaDosEventos: View {
    let viagem: Direcao.Viagem
    let eventos: [Direcao.Viagem.Evento]

    var body: some View {
        VStack(spacing: 6) {
            Capsule().fill(Tema.trilho).frame(height: 6)
                .overlay {
                    GeometryReader { g in
                        ForEach(Array(eventos.enumerated()), id: \.offset) { _, e in
                            let parte = min(1, max(0, (e.t - viagem.inicio) / max(1, viagem.fim - viagem.inicio)))
                            Circle().fill(e.qual == .freada ? Tema.perigo : Tema.atencao).frame(width: 14, height: 14).position(x: 7 + (g.size.width - 14) * parte, y: 3)
                        }
                    }
                }
                .frame(height: 14)
            HStack {
                Text(Textos.hora(Date(timeIntervalSince1970: viagem.inicio)))
                Spacer()
                Text(Textos.hora(Date(timeIntervalSince1970: viagem.fim)))
            }
            .font(.caption)
            .foregroundStyle(Tema.secundario)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(eventos.map { "\($0.nome) às \(Textos.hora(Date(timeIntervalSince1970: $0.t)))" }.joined(separator: ", "))
    }
}
