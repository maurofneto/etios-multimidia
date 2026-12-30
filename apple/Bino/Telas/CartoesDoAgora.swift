import SwiftUI

/// Quanto do caminho já foi, com o carro andando na barra.
struct CartaoDoPercurso: View {
    let rota: AgoraNoCarro.Rota
    let agora: Date

    private var faltam: Double? { rota.chegada.map { $0 - agora.timeIntervalSince1970 } }

    /// O nome não vem quando este iPhone não pode ver onde o carro está.
    private var destino: String {
        let nome = rota.destino.flatMap { $0.isEmpty ? nil : $0 }
        guard let km = rota.km_faltam.map({ "\(Textos.numero($0, casas: 1)) km" }) else { return nome ?? "" }
        let texto = nome.map { "\($0), faltam \(km)" } ?? "Faltam \(km)"
        return rota.parada.map { "\(texto), com parada em \($0)" } ?? texto
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) { topo }
                VStack(alignment: .leading, spacing: 8) { topo }
            }
            if let parte = rota.percorrido { TrilhoComCarro(parte: parte) }
            Text(verbatim: destino)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .font(.subheadline)
            .foregroundStyle(Tema.secundario)
        }
        .padding(16)
        .background(Tema.cartao, in: .rect(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var topo: some View {
        if let parte = rota.percorrido { NumeroGrande(valor: "\(Int((parte * 100).rounded()))%", unidade: "percorridos", base: 40) }
        Spacer(minLength: 8)
        if let faltam, let chegada = rota.chegada {
            VStack(alignment: .trailing, spacing: 0) {
                Text(Textos.duracao(max(0, faltam))).font(.title3.weight(.semibold))
                Text("chega \(Textos.hora(Date(timeIntervalSince1970: chegada)))").font(.subheadline).foregroundStyle(Tema.secundario)
            }
            .fixedSize()
        }
    }
}

private struct TrilhoComCarro: View {
    let parte: Double
    private let carro = 34.0

    var body: some View {
        GeometryReader { g in
            let x = (g.size.width - carro) * parte
            Capsule().fill(Tema.trilho).frame(height: 8).frame(maxHeight: .infinity, alignment: .bottom)
            Capsule().fill(Tema.acao).frame(width: x + carro / 2, height: 8).frame(maxHeight: .infinity, alignment: .bottom)
            Image(systemName: "car.side.fill")
                .resizable()
                .scaledToFit()
                .frame(width: carro)
                // O desenho do sistema olha para a esquerda.
                .scaleEffect(x: -1)
                .foregroundStyle(Tema.texto)
                .offset(x: x, y: 2)
        }
        .frame(height: 30)
        .accessibilityHidden(true)
    }
}

/// A viagem em andamento quando não há rota na central.
struct CartaoDaViagemAtual: View {
    let viagem: EstadoDoCarro.Viagem
    let leitura: Date

    var body: some View {
        Numeros(
            (Textos.numero(viagem.km, casas: 1), "km rodados"),
            (Textos.duracao(max(0, leitura.timeIntervalSince(viagem.inicio))), "de viagem"),
            (viagem.kmPorLitro.map { Textos.numero($0, casas: 1) }, "km por litro")
        )
    }
}

struct CartaoDaMusica: View {
    let modelo: ModeloDoAgora
    let musica: AgoraNoCarro.Musica
    let ocupado: Bool
    /// Nulo sem a ligação de comandos.
    var tocar: (() -> Void)?

    private var tocando: Bool { musica.tocando == true }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(tocando ? "Tocando no carro" : "Pausada no carro").font(.subheadline).foregroundStyle(Tema.secundario)
                    Text(verbatim: musica.titulo ?? "").font(.headline).lineLimit(2)
                    if let artista = musica.artista, !artista.isEmpty { Text(verbatim: artista).font(.subheadline).foregroundStyle(Tema.secundario).lineLimit(1) }
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 8)
                if let tocar {
                    Button(action: tocar) {
                        Image(systemName: tocando ? "pause.fill" : "play.fill")
                            .font(.title2)
                            .foregroundStyle(.white)
                            .frame(width: 56, height: 56)
                            .background(Tema.botao, in: .circle)
                            .shadow(color: .black.opacity(0.3), radius: 6, y: 3)
                    }
                    .buttonStyle(.plain)
                    .disabled(ocupado)
                    .accessibilityLabel(tocando ? "Pausar" : "Tocar")
                }
            }
            if let duracao = musica.duracao_s, duracao > 0, modelo.dados?.musica?.posicao_s != nil {
                TimelineView(.periodic(from: .now, by: 1)) { relogio in
                    let posicao = modelo.posicao(em: relogio.date) ?? 0
                    VStack(spacing: 6) {
                        Barrinha(parte: posicao / duracao, cor: Tema.acao)
                        HStack {
                            Text(Self.tempo(posicao))
                            Spacer()
                            Text(Self.tempo(duracao))
                        }
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(Tema.secundario)
                    }
                }
                .accessibilityHidden(true)
            }
        }
        .padding(16)
        .background(Tema.cartao, in: .rect(cornerRadius: 16))
    }

    private static func tempo(_ s: Double) -> String { "\(Int(s) / 60):\(String(format: "%02d", Int(s) % 60))" }
}

struct CartaoDoCompromisso: View {
    let modelo: ModeloDoCompromisso
    let compromisso: CompromissoDaAgenda
    let agora: Date
    let ir: (String) -> Void

    private var quando: String {
        let dia = Calendar.current.isDate(compromisso.inicio, inSameDayAs: agora) ? "" : "\(FerramentaAgenda.dia(compromisso.inicio, agora: agora)), "
        return dia + Textos.hora(compromisso.inicio)
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Próximo compromisso").font(.subheadline).foregroundStyle(Tema.secundario)
                Text(verbatim: "\(compromisso.titulo), \(quando)").font(.headline).lineLimit(2)
                if let c = modelo.caminho {
                    Text("\(Textos.numero(c.km, casas: c.km < 10 ? 1 : 0)) km, \(Textos.duracao(c.segundos))").font(.subheadline).foregroundStyle(Tema.secundario)
                } else if modelo.podePedirLocal {
                    Button("Ver km e minutos") { Task { await modelo.pedirLocal() } }
                        .font(.subheadline)
                        .foregroundStyle(Tema.acao)
                        .frame(minHeight: 32)
                }
            }
            Spacer(minLength: 8)
            if let local = compromisso.local {
                Button { ir(local) } label: {
                    Text("Ir").font(.headline).foregroundStyle(.white).frame(minWidth: 64, minHeight: 44).background(Tema.botao, in: .capsule)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Ir para \(compromisso.titulo)")
                .accessibilityHint("Abre Enviar destino")
            }
        }
        .padding(16)
        .background(Tema.cartao, in: .rect(cornerRadius: 16))
    }
}
