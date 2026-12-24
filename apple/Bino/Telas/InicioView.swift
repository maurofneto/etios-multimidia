import SwiftUI

struct InicioView: View {
    let modelo: ModeloDoInicio
    @Bindable var navegacao: Navegacao
    let conectar: () -> Void
    @AppStorage(Atalho.chave) private var atalhos = Atalho.padrao
    @State private var confirmar: Comando?
    @Environment(\.openURL) private var abrir

    var body: some View {
        NavigationStack(path: $navegacao.noInicio) {
            // Redesenha para a idade da leitura andar mesmo sem dado novo.
            TimelineView(.periodic(from: .now, by: 15)) { relogio in
                Pagina { conteudo(agora: max(relogio.date, .now)) }
            }
            // Tarefa própria: o gesto não cancela a leitura quando a tela redesenha.
            .refreshable { await Task { await modelo.atualizar(completo: true) }.value }
            .confirmarComando($confirmar) { cmd in Task { await modelo.comandos?.enviar(cmd) } }
            .toolbar(.hidden, for: .navigationBar)
            .navigationTitle("Início")
            .telasDoCarro(modelo, navegacao)
        }
    }

    @ViewBuilder private func conteudo(agora: Date) -> some View {
        if modelo.modo == .exemplo {
            AvisoDeExemplo(ligar: conectar)
        } else if let erro = modelo.erro {
            AvisoDeErro(erro: erro, estado: modelo.estado, agora: agora)
        } else if modelo.estado?.incompleto == true {
            Aviso(texto: "Parte dos dados não atualizou agora.", cor: Tema.atencao)
        }

        if let estado = modelo.estado {
            Cabecalho(nome: modelo.nomeDoCarro ?? "Bino", inicial: modelo.perfil?.nomeLimpo?.first, estado: estado, agora: agora) { navegacao.escolher(.ajustes) }
            CarroView(estado: estado)
            let rota = modelo.agora?.rota(em: agora)
            if rota != nil || estado.naEstrada(em: agora) {
                if let rota {
                    CartaoDoPercurso(rota: rota, agora: agora)
                } else if let viagem = estado.viagemAtual(em: agora) {
                    CartaoDaViagemAtual(viagem: viagem, leitura: estado.leituraEm ?? agora)
                }
                Numeros(
                    (estado.autonomiaKm.map { "\(Textos.kmAproximado($0))" }, "km de autonomia"),
                    (estado.velocidade.map { Textos.numero($0) }, "km/h agora"),
                    (estado.motorC.map { "\(Textos.numero($0))°" }, "no motor")
                )
                musica(agora)
                compromisso(agora)
                Text("Se você é o motorista, deixe o celular guardado e fale com o Bino pela tela do carro.")
                    .font(.subheadline)
                    .foregroundStyle(Tema.secundario)
            } else {
                Button { navegacao.noInicio.append(.tanque) } label: { TanqueNoInicio(estado: estado) }
                    .buttonStyle(.plain)
                    .accessibilityHint("Abre o tanque")
                let escolhidos = Atalho.ler(atalhos)
                if !escolhidos.isEmpty { AtalhosView(atalhos: escolhidos, ocupado: modelo.comandos?.ocupado == true, tocar: tocar) }
                if let comandos = modelo.comandos { AndamentoDoComando(modelo: comandos) }
                compromisso(agora)
                musica(agora)
                linhas(estado, agora)
            }
        } else if modelo.erro != nil {
            Button("Tentar de novo") { Task { await modelo.atualizar(completo: true) } }.buttonStyle(.bordered).foregroundStyle(Tema.acao)
            Button("Abrir Ajustes") { navegacao.escolher(.ajustes) }.buttonStyle(.bordered).foregroundStyle(Tema.acao)
        } else {
            ProgressView("Consultando o carro").frame(maxWidth: .infinity).padding(.top, 80)
        }
    }

    @ViewBuilder private func musica(_ agora: Date) -> some View {
        if let doCarro = modelo.agora, let m = doCarro.musica(em: agora) {
            CartaoDaMusica(modelo: doCarro, musica: m, ocupado: modelo.comandos?.ocupado == true, tocar: modelo.comandos == nil ? nil : { confirmar = .midia_alternar })
        }
    }

    @ViewBuilder private func compromisso(_ agora: Date) -> some View {
        if modelo.modo == .ligado, let c = modelo.compromisso.proximo, c.inicio > agora {
            CartaoDoCompromisso(modelo: modelo.compromisso, compromisso: c, agora: agora) { navegacao.folha = .destinoPara($0) }
        }
    }

    private func linhas(_ estado: EstadoDoCarro, _ agora: Date) -> some View {
        Cartao {
            if !modelo.abastecimentos.fila.isEmpty {
                LinhaDoCartao(titulo: "Falta enviar abastecimento", detalhe: "Guardado neste iPhone", ponto: Tema.atencao) { navegacao.noInicio.append(.tanque) }
                Divisor()
            }
            LinhaDoCartao(titulo: "Saúde", detalhe: estado.manutencao?.texto ?? Textos.semDado, ponto: estado.corDaSaude) { navegacao.noInicio.append(.saude) }
            Divisor()
            LinhaDoCartao(titulo: modelo.soMeus ? "Suas viagens" : "Viagens", detalhe: estado.textoDeViagens(em: agora)) { navegacao.escolher(.viagens) }
            Divisor()
            if case .parado(let posicao) = estado.localizacao {
                LinhaDoCartao(titulo: "Onde está o carro", detalhe: "Ver no Mapas") { abrir(posicao.urlDoMapas) }
            } else {
                LinhaDoCartao(titulo: "Onde está o carro", detalhe: estado.textoSemPosicao)
            }
        }
    }

    private func tocar(_ atalho: Atalho) {
        if let cmd = atalho.comando { return modelo.comandos == nil ? conectar() : (confirmar = cmd) }
        switch atalho {
        case .destino: if modelo.destinos == nil { conectar() } else { navegacao.folha = .destino }
        case .abastecer:
            Task {
                if modelo.abastecimentos.dados == nil { await modelo.abastecimentos.atualizar() }
                // Sem permissão, a tela do tanque explica onde liberar.
                if modelo.abastecimentos.podeRegistrar { navegacao.folha = .registrar } else if navegacao.noInicio.isEmpty { navegacao.noInicio = [.tanque] }
            }
        case .tanque: navegacao.noInicio.append(.tanque)
        case .saude: navegacao.noInicio.append(.saude)
        case .direcao: navegacao.noInicio.append(.direcao)
        case .central: navegacao.noInicio.append(.central)
        case .musica, .escurecer, .clarear: break
        }
    }
}

struct Aviso: View {
    let texto: String
    let cor: Color

    var body: some View {
        Label(texto, systemImage: "exclamationmark.triangle.fill")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(cor)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cor.opacity(0.14), in: .rect(cornerRadius: 10))
            .accessibilityElement(children: .combine)
    }
}

private struct AvisoDeExemplo: View {
    let ligar: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Aviso(texto: "Dados de exemplo, não são do seu carro", cor: Tema.atencao)
            Button(action: ligar) {
                Text("Conectar ao carro").foregroundStyle(Tema.acao).frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        }
    }
}

private struct AvisoDeErro: View {
    let erro: ErroDoPainel
    let estado: EstadoDoCarro?
    let agora: Date

    var body: some View {
        Aviso(texto: texto, cor: Tema.perigo)
    }

    private var texto: String {
        guard let leitura = estado?.leituraEm else { return erro.mensagem }
        return "\(erro.mensagem) Mostrando a última leitura, de \(Textos.idade(agora.timeIntervalSince(leitura))) atrás."
    }
}

private struct Cabecalho: View {
    let nome: String
    let inicial: Character?
    let estado: EstadoDoCarro
    let agora: Date
    let abrirAjustes: () -> Void

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: nome).font(.title.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Text(estado.textoDaSituacao(em: agora))
                    .foregroundStyle(Tema.secundario)
                    .accessibilityLabel(estado.textoDaSituacao(em: agora, falado: true))
            }
            Spacer(minLength: 8)
            Button(action: abrirAjustes) {
                Group {
                    if let inicial { Text(verbatim: String(inicial).uppercased()).font(.headline) } else { Image(systemName: "person.fill") }
                }
                .foregroundStyle(Tema.texto)
                .frame(width: 44, height: 44)
                .background(Tema.trilho, in: .circle)
            }
            .buttonStyle(.plain)
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .accessibilityLabel("Ajustes")
        }
    }
}

private struct AtalhosView: View {
    let atalhos: [Atalho]
    let ocupado: Bool
    let tocar: (Atalho) -> Void
    @Environment(\.dynamicTypeSize) private var tamanhoDoTexto

    var body: some View {
        // Com texto muito grande, os nomes não cabem lado a lado.
        let colunas = tamanhoDoTexto.isAccessibilitySize ? 2 : 4
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: colunas), spacing: 16) {
            ForEach(atalhos) { atalho in
                Button { tocar(atalho) } label: {
                    VStack(spacing: 8) {
                        Image(systemName: atalho.icone)
                            .font(.system(size: 21))
                            .frame(width: 54, height: 54)
                            .background(Tema.cartao, in: .circle)
                        Text(atalho.nome).font(.footnote).foregroundStyle(Tema.secundario)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .disabled(atalho.comando != nil && ocupado)
                .accessibilityLabel(atalho.descricao)
            }
        }
    }
}

private extension EstadoDoCarro.Posicao {
    /// Esquema do próprio app Mapas: a coordenada não passa por site nenhum.
    var urlDoMapas: URL {
        let ponto = String(format: "%.6f,%.6f", locale: Locale(identifier: "en_US_POSIX"), latitude, longitude)
        return URL(string: "maps://?ll=\(ponto)&q=Carro")!
    }
}
