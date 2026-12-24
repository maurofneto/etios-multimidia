import SwiftUI

/// A aba Carro: o desenho e o caminho para cada parte.
struct GaragemView: View {
    let modelo: ModeloDoInicio
    @Bindable var navegacao: Navegacao

    var body: some View {
        NavigationStack(path: $navegacao.noCarro) {
            TimelineView(.periodic(from: .now, by: 15)) { relogio in
                Pagina {
                    if let estado = modelo.estado {
                        CarroView(estado: estado)
                        Cartao {
                            LinhaDoCartao(titulo: "Tanque", detalhe: tanque(estado)) { navegacao.noCarro.append(.tanque) }
                            Divisor()
                            LinhaDoCartao(titulo: "Direção", detalhe: "Como cada viagem foi dirigida") { navegacao.noCarro.append(.direcao) }
                            Divisor()
                            LinhaDoCartao(titulo: "Saúde", detalhe: estado.textoDaSaude) { navegacao.noCarro.append(.saude) }
                            Divisor()
                            LinhaDoCartao(titulo: "Tela do carro", detalhe: "Música, voz do mapa e claridade") { navegacao.noCarro.append(.central) }
                        }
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
            .refreshable { await Task { await modelo.atualizar(completo: true) }.value }
            .navigationTitle("Carro")
            .navigationBarTitleDisplayMode(.inline)
            .telasDoCarro(modelo, navegacao)
        }
    }

    private func tanque(_ e: EstadoDoCarro) -> String {
        let partes = [e.nivelDoTanque.map { "\(Int(($0 * 100).rounded()))%" }, e.autonomiaKm.map { "uns \(Textos.kmAproximado($0)) km" }].compactMap(\.self)
        return partes.isEmpty ? Textos.semDado : partes.joined(separator: ", ")
    }
}

extension EstadoDoCarro {
    private var avisosDeSaude: Int { manutencao?.itens.count { $0.status == .logo || $0.status == .vencido } ?? 0 }

    var textoDaSaude: String {
        guard let manutencao, manutencao.pior != .semDado else { return Textos.semDado }
        return avisosDeSaude == 0 ? "Manutenção em dia" : "\(avisosDeSaude) \(avisosDeSaude == 1 ? "aviso" : "avisos")"
    }

    var corDaSaude: Color {
        switch manutencao?.pior ?? .semDado {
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

    var body: some View {
        Pagina {
            if let estado = modelo.estado {
                CarroView(estado: estado)
                VStack(alignment: .leading, spacing: 4) {
                    Text(estado.textoDaSaude).font(.title2.weight(.semibold))
                    if let proximo = estado.manutencao?.texto { Text(proximo).foregroundStyle(Tema.secundario) }
                }
                .accessibilityElement(children: .combine)
                if let itens = estado.manutencao?.itens, !itens.isEmpty {
                    Bloco(titulo: "Próximos quilômetros") {
                        ForEach(Array(itens.enumerated()), id: \.offset) { _, item in
                            HStack(alignment: .firstTextBaseline) {
                                Circle().fill(cor(item.status)).frame(width: 9, height: 9).accessibilityHidden(true)
                                Text(verbatim: item.nome)
                                Spacer(minLength: 12)
                                Text(item.prazo ?? Textos.semDado).foregroundStyle(Tema.secundario).multilineTextAlignment(.trailing)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
                Bloco(titulo: "Na última leitura") {
                    LabeledContent("Bateria", value: estado.bateriaV.map { "\(Textos.numero($0, casas: 1)) V" } ?? Textos.semDado)
                    LabeledContent("Temperatura do motor", value: estado.motorC.map { "\(Textos.numero($0)) °C" } ?? Textos.semDado)
                    LabeledContent("Códigos de falha", value: "Em breve")
                    Text(estado.textoDaSituacao(em: .now)).font(.footnote).foregroundStyle(Tema.secundario)
                }
                if modelo.conversa != nil {
                    Button { navegacao.bino = true } label: { Text("Falar com o Bino").frame(maxWidth: .infinity, minHeight: 30) }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .foregroundStyle(Tema.acao)
                }
            }
        }
        .refreshable { await Task { await modelo.atualizar(completo: true) }.value }
        .navigationTitle("Saúde")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func cor(_ s: Manutencao.Status) -> Color {
        switch s {
        case .ok: Tema.ok
        case .logo: Tema.atencao
        case .vencido: Tema.perigo
        case .semDado: Tema.secundario
        }
    }
}

/// A lista fechada de comandos do contrato. Cada um pede confirmação antes de sair.
struct TelaDoCarroView: View {
    let modelo: ModeloDeComandos
    @State private var confirmar: Comando?

    private static let grupos: [(String, [Comando])] = [
        ("Música", [.midia_alternar, .midia_proxima, .midia_anterior]),
        ("Claridade da tela", [.tema_escuro, .tema_claro, .tema_auto]),
        ("Voz do mapa", [.voz_normal, .voz_menos, .voz_alertas, .voz_mudo]),
        ("Rota", [.cancelar_rota]),
    ]

    var body: some View {
        Pagina {
            AndamentoDoComando(modelo: modelo)
            ForEach(Self.grupos, id: \.0) { grupo in
                VStack(alignment: .leading, spacing: 10) {
                    Text(grupo.0).font(.headline).accessibilityAddTraits(.isHeader)
                    Cartao {
                        ForEach(grupo.1, id: \.self) { cmd in
                            LinhaDoCartao(titulo: cmd.nome) { confirmar = cmd }
                            if cmd != grupo.1.last { Divisor() }
                        }
                    }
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
