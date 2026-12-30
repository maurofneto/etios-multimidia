import SwiftUI

/// A aba Carro: o desenho e o caminho para cada parte.
struct GaragemView: View {
    let modelo: ModeloDoInicio
    @Bindable var navegacao: Navegacao
    @Environment(\.dynamicTypeSize) private var tamanhoDoTexto

    var body: some View {
        NavigationStack(path: $navegacao.noCarro) {
            TimelineView(.periodic(from: .now, by: 15)) { relogio in
                Pagina {
                    if let estado = modelo.estado {
                        CarroView(estado: estado)
                        cartoes(estado, agora: max(relogio.date, .now))
                        Text(estado.textoDaSituacao(em: max(relogio.date, .now)))
                            .font(.subheadline)
                            .foregroundStyle(Tema.secundario)
                            .frame(maxWidth: .infinity)
                    } else if let erro = modelo.erro {
                        Aviso(texto: erro.mensagem, cor: Tema.perigo)
                    } else {
                        ProgressView("Consultando o carro").frame(maxWidth: .infinity).padding(.top, 80)
                    }
                }
            }
            .refreshable { await Task { await modelo.atualizar(completo: true); await modelo.direcao?.atualizar() }.value }
            .task(id: modelo.modo) { await modelo.direcao?.atualizar() }
            .navigationTitle("Carro")
            .navigationBarTitleDisplayMode(.inline)
            .telasDoCarro(modelo, navegacao)
        }
    }

    private func cartoes(_ e: EstadoDoCarro, agora: Date) -> some View {
        let direcao = modelo.direcao?.dados?.geral(em: agora)
        let ligada = switch e.situacao(em: agora) {
        case .emMovimento, .ligado: true
        case .simulacao, .semNenhumaLeitura, .semLeituraHa: false
        }
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: tamanhoDoTexto.isAccessibilitySize ? 1 : 2), spacing: 12) {
            CartaoDoCarro(
                nome: "Tanque", tanque: e, resumo: e.textoDoNivel ?? Textos.semDado,
                detalhe: [e.autonomiaKm.map { "Uns \(Textos.kmAproximado($0)) km" }, e.kmPorLitro.map { "\(Textos.numero($0, casas: 1)) km/l" }].compactMap(\.self).joined(separator: ", ")
            ) { navegacao.noCarro.append(.tanque) }
            CartaoDoCarro(nome: "Direção", icone: "steeringwheel", resumo: direcao?.palavra ?? Textos.semDado, detalhe: direcao?.frase ?? "Como cada viagem foi dirigida") {
                navegacao.noCarro.append(.direcao)
            }
            CartaoDoCarro(nome: "Saúde", icone: "wrench.and.screwdriver.fill", resumo: e.resumoDaSaude, detalhe: e.manutencao?.proximo.map { [$0.nome, $0.prazo].compactMap(\.self).joined(separator: ", ") } ?? "Manutenção sem dado", cor: e.corDaSaude) {
                navegacao.noCarro.append(.saude)
            }
            CartaoDoCarro(nome: "Tela do carro", icone: "display", resumo: ligada ? "Ligada" : "Sem sinal", detalhe: "Música, voz e claridade") { navegacao.noCarro.append(.central) }
        }
    }
}

private struct CartaoDoCarro: View {
    let nome: String
    var icone: String?
    var tanque: EstadoDoCarro?
    let resumo: String
    let detalhe: String
    var cor = Tema.texto
    let abrir: () -> Void

    var body: some View {
        Button(action: abrir) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(nome).font(.subheadline)
                    Spacer()
                    if let icone { Image(systemName: icone).font(.subheadline) }
                }
                .foregroundStyle(Tema.secundario)
                Spacer(minLength: 8)
                HStack(spacing: 10) {
                    if let tanque { TanqueDesenhado(estado: tanque, altura: 48) }
                    Text(resumo).font(.title.weight(.semibold)).foregroundStyle(cor).lineLimit(1).minimumScaleFactor(0.5)
                }
                Text(verbatim: detalhe).font(.footnote).foregroundStyle(Tema.secundario).lineLimit(2, reservesSpace: true).multilineTextAlignment(.leading)
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 150, alignment: .leading)
            .background(Tema.cartao, in: .rect(cornerRadius: 16))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(nome), \(resumo), \(detalhe)")
        .accessibilityAddTraits(.isButton)
    }
}

extension EstadoDoCarro {
    var avisosDeSaude: Int { manutencao?.itens.count { $0.status == .logo || $0.status == .vencido } ?? 0 }

    var textoDaSaude: String {
        guard let manutencao, manutencao.pior != .semDado else { return Textos.semDado }
        return avisosDeSaude == 0 ? "Manutenção em dia" : "\(avisosDeSaude) \(avisosDeSaude == 1 ? "aviso" : "avisos")"
    }

    /// Só pelo que o painel mede: manutenção, motor e bateria. Os códigos de falha ainda não chegam.
    var podeRodar: String {
        guard let pior = manutencao?.pior, pior != .semDado else { return Textos.semDado }
        return pior == .vencido || textoDoMotor == "Quente demais" || textoDaBateria == "Baixa" ? "Precisa de atenção" : "Pode rodar"
    }

    var resumoDaSaude: String { avisosDeSaude == 0 && textoDaSaude != Textos.semDado ? "Em dia" : textoDaSaude }

    var corDaSaude: Color { (manutencao?.pior ?? .semDado).cor }
}

private extension Manutencao.Status {
    var cor: Color {
        switch self {
        case .ok: Tema.ok
        case .logo: Tema.atencao
        case .vencido: Tema.perigo
        case .semDado: Tema.secundario
        }
    }
}

/// Manutenção e o que a última leitura mediu. O painel ainda não manda os códigos de falha.
struct SaudeView: View {
    let modelo: ModeloDoInicio
    let navegacao: Navegacao
    @Environment(\.dynamicTypeSize) private var tamanhoDoTexto

    var body: some View {
        Pagina {
            if let estado = modelo.estado {
                CarroView(estado: estado)
                VStack(alignment: .leading, spacing: 6) {
                    Text(estado.podeRodar).font(.largeTitle.weight(.bold))
                    if estado.podeRodar != Textos.semDado {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Circle().fill(estado.corDaSaude).frame(width: 9, height: 9).accessibilityHidden(true)
                            Text(estado.avisosDeSaude == 0 ? "Manutenção em dia" : "\(estado.textoDaSaude) de manutenção").foregroundStyle(Tema.secundario)
                        }
                    }
                }
                .accessibilityElement(children: .combine)
                if estado.avisosDeSaude > 0, let item = estado.manutencao?.proximo {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(verbatim: item.nome).font(.headline)
                        if let prazo = item.prazo { Text(item.status == .vencido ? "Venceu: \(prazo)" : "Vence \(prazo)").foregroundStyle(Tema.secundario) }
                        if modelo.conversa != nil {
                            Button { navegacao.bino = true } label: { Text("Falar com o Bino").frame(maxWidth: .infinity, minHeight: 30) }
                                .buttonStyle(.bordered)
                                .buttonBorderShape(.capsule)
                                .foregroundStyle(Tema.acao)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Tema.cartao, in: .rect(cornerRadius: 16))
                }
                VStack(alignment: .leading, spacing: 10) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: tamanhoDoTexto.isAccessibilitySize ? 1 : 2), spacing: 12) {
                        CartaoDeMedida(nome: "Motor", valor: estado.motorC.map { "\(Textos.numero($0))°" }, detalhe: estado.textoDoMotor)
                        CartaoDeMedida(nome: "Bateria", valor: estado.bateriaV.map { "\(Textos.numero($0, casas: 1)) V" }, detalhe: estado.textoDaBateria)
                        CartaoDeMedida(nome: "Combustível", valor: estado.textoDoNivel, detalhe: estado.litrosNoTanque.map { "\(Textos.numero($0, casas: 1)) litros" })
                        CartaoDeMedida(nome: "Falhas", valor: "Em breve", detalhe: "Códigos do carro", apagado: true)
                    }
                    Text(estado.textoDaSituacao(em: .now)).font(.footnote).foregroundStyle(Tema.secundario)
                }
                if let itens = estado.manutencao?.itens, !itens.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Próximos quilômetros").font(.headline).accessibilityAddTraits(.isHeader)
                        ForEach(Array(itens.enumerated()), id: \.offset) { _, item in CartaoDaManutencao(item: item) }
                    }
                }
            }
        }
        .refreshable { await Task { await modelo.atualizar(completo: true) }.value }
        .navigationTitle("Saúde")
        .navigationBarTitleDisplayMode(.inline)
    }
}

extension EstadoDoCarro {
    /// Faixas largas, só para dizer se o número foge do comum.
    var textoDoMotor: String? { motorC.map { $0 < 60 ? "Frio" : $0 <= 105 ? "Normal" : "Quente demais" } }
    /// Com o motor ligado o alternador sobe a tensão, por isso o normal vai até 15 V.
    var textoDaBateria: String? { bateriaV.map { $0 < 11.8 ? "Baixa" : $0 <= 15 ? "Normal" : "Alta" } }
}

private struct CartaoDeMedida: View {
    let nome: String
    let valor: String?
    let detalhe: String?
    var apagado = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(nome).font(.subheadline).foregroundStyle(Tema.secundario)
            Spacer(minLength: 8)
            Text(valor ?? Textos.semDado).font(.title2.weight(.semibold)).foregroundStyle(apagado || valor == nil ? Tema.secundario : Tema.texto).lineLimit(1).minimumScaleFactor(0.6)
            Text(detalhe ?? " ").font(.footnote).foregroundStyle(Tema.secundario)
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 112, alignment: .leading)
        .background(Tema.cartao, in: .rect(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }
}

private struct CartaoDaManutencao: View {
    let item: Manutencao.Item

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: item.nome).fontWeight(.semibold)
                Spacer(minLength: 12)
                Text(item.prazo ?? Textos.semDado).foregroundStyle(item.status == .ok ? Tema.secundario : item.status.cor).multilineTextAlignment(.trailing)
            }
            if let usado = item.usado { Barrinha(parte: usado, cor: item.status.cor) }
        }
        .padding(16)
        .background(Tema.cartao, in: .rect(cornerRadius: 16))
        .accessibilityElement(children: .combine)
        .accessibilityValue(item.usado.map { "\(Int(($0 * 100).rounded())) por cento do prazo" } ?? "")
    }
}

/// A lista fechada de comandos do contrato. Cada um pede confirmação antes de sair.
struct TelaDoCarroView: View {
    let modelo: ModeloDeComandos
    @State private var confirmar: Comando?
    @Environment(\.dynamicTypeSize) private var tamanhoDoTexto

    private static let grupos: [(String, [Comando])] = [
        ("Música", [.midia_anterior, .midia_alternar, .midia_proxima]),
        ("Claridade da tela", [.tema_escuro, .tema_claro, .tema_auto]),
        ("Voz do mapa", [.voz_normal, .voz_menos, .voz_alertas, .voz_mudo]),
        ("Rota", [.outras_rotas, .tirar_parada, .cancelar_rota]),
    ]

    var body: some View {
        Pagina {
            AndamentoDoComando(modelo: modelo)
            ForEach(Self.grupos, id: \.0) { grupo in
                VStack(alignment: .leading, spacing: 10) {
                    Text(grupo.0).font(.headline).accessibilityAddTraits(.isHeader)
                    let jeito = tamanhoDoTexto.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 16)) : AnyLayout(HStackLayout(alignment: .top, spacing: 6))
                    jeito { ForEach(grupo.1, id: \.self) { cmd in BotaoDoComando(comando: cmd) { confirmar = cmd } } }
                        .padding(16)
                        .background(Tema.cartao, in: .rect(cornerRadius: 16))
                }
            }
            .disabled(modelo.ocupado)
            Text("Nada muda no carro sem você confirmar. O pedido vale por 30 segundos e depois some.")
                .font(.footnote)
                .foregroundStyle(Tema.secundario)
        }
        .confirmarComando($confirmar) { cmd in Task { await modelo.enviar(cmd) } }
        .navigationTitle("Tela do carro")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct BotaoDoComando: View {
    let comando: Comando
    let tocar: () -> Void

    var body: some View {
        Button(action: tocar) {
            VStack(spacing: 8) {
                Image(systemName: comando.icone).font(.title3).frame(width: 58, height: 58).background(Tema.trilho, in: .circle)
                Text(comando.curto).font(.footnote).foregroundStyle(Tema.secundario).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(comando.nome)
    }
}

private extension Comando {
    /// Cabe no botão: o grupo já diz do que se trata.
    var curto: String {
        switch self {
        case .midia_alternar: "Tocar"
        case .midia_proxima: "Próxima"
        case .midia_anterior: "Anterior"
        case .voz_normal: "Normal"
        case .voz_menos: "Menos avisos"
        case .voz_alertas: "Só alertas"
        case .voz_mudo: "Sem som"
        case .tema_claro: "Clara"
        case .tema_escuro: "Escura"
        case .tema_auto: "Automática"
        case .cancelar_rota: "Encerrar"
        case .tirar_parada: "Tirar parada"
        case .outras_rotas: "Outras rotas"
        }
    }

    var icone: String {
        switch self {
        case .midia_alternar: "playpause.fill"
        case .midia_proxima: "forward.fill"
        case .midia_anterior: "backward.fill"
        case .voz_normal: "speaker.wave.3.fill"
        case .voz_menos: "speaker.wave.1.fill"
        case .voz_alertas: "exclamationmark.triangle.fill"
        case .voz_mudo: "speaker.slash.fill"
        case .tema_claro: "sun.max.fill"
        case .tema_escuro: "moon.fill"
        case .tema_auto: "circle.lefthalf.filled"
        case .cancelar_rota: "xmark.circle.fill"
        case .tirar_parada: "mappin.slash"
        case .outras_rotas: "arrow.triangle.branch"
        }
    }
}
