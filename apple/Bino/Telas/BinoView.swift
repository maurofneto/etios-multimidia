import SwiftUI

/// Conversa por texto. As ações do Bino só abrem telas preenchidas: salvar e enviar são sempre da pessoa.
struct BinoView: View {
    let modelo: ModeloDoInicio
    let conversa: ModeloDaConversa
    @Environment(\.dismiss) private var fechar
    @Environment(\.scenePhase) private var fase
    @State private var texto = ""
    @State private var aberta: Aberta?
    @FocusState private var digitando: Bool

    private static let sugestoes = ["Preciso abastecer?", "Quanto gastei esta semana?", "Como está o carro?", "Me leva para casa"]

    private enum Aberta: Identifiable {
        case abastecer(RascunhoDeAbastecimento), abastecimentos, destino(EnviarDestinoView.Pedido?), conexao

        var id: String {
            switch self {
            case .abastecer: "abastecer"
            case .abastecimentos: "abastecimentos"
            case .destino: "destino"
            case .conexao: "conexao"
            }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { rolagem in
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) { conteudo }
                        .padding(20)
                        .frame(maxWidth: 640)
                        .frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: conversa.falas) { _, falas in
                    guard let ultima = falas.last else { return }
                    withAnimation { rolagem.scrollTo(ultima.id, anchor: .top) }
                }
            }
            .background(Tema.fundo.ignoresSafeArea())
            .foregroundStyle(Tema.texto)
            .navigationTitle("Bino")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fechar") { fechar() } } }
            .safeAreaInset(edge: .bottom) { if conversa.podePerguntar { campo } }
            .sheet(item: $aberta) { tela in
                switch tela {
                case .abastecer(let rascunho): RegistrarAbastecimentoView(modelo: modelo.abastecimentos, rascunho: rascunho)
                case .abastecimentos:
                    AbastecimentoView(modelo: modelo.abastecimentos, combustivel: modelo.estado?.combustivel, acessoRecusado: modelo.erro == .recusado)
                case .destino(let pedido):
                    if let destinos = modelo.destinos {
                        EnviarDestinoView(modelo: destinos, acessoRecusado: modelo.erro == .recusado, pedido: pedido)
                    }
                case .conexao: ConexaoView(modelo: modelo)
                }
            }
        }
        .tint(Tema.acao)
        .task(id: fase) { if fase == .active { await conversa.atualizar() } }
    }

    @ViewBuilder private var conteudo: some View {
        if conversa.semRota, modelo.erro != .recusado {
            ContentUnavailableView("Em breve", systemImage: "bubble.left.and.text.bubble.right", description: Text("O painel do carro ainda não tem esta parte."))
        } else if let erro = conversa.erro {
            Aviso(texto: erro.mensagem, cor: Tema.perigo)
            Button("Tentar de novo") { Task { await conversa.atualizar() } }.buttonStyle(.bordered).foregroundStyle(Tema.acao)
        } else if conversa.situacao == nil {
            ProgressView("Consultando o painel").frame(maxWidth: .infinity).padding(.top, 60)
        }
        if conversa.semPermissao {
            Bloco(titulo: "Para perguntar por aqui") {
                Text("Com o carro parado, abra no painel Ajustes > Conexões > Celulares e ligue \"perguntas ao Bino\" neste iPhone.")
                    .foregroundStyle(Tema.secundario)
                Button("Já liguei") { Task { await conversa.atualizar() } }.buttonStyle(.bordered).foregroundStyle(Tema.acao)
            }
        }
        if conversa.falas.isEmpty, conversa.podePerguntar {
            VStack(alignment: .leading, spacing: 10) {
                Text("Pergunte sobre o carro, os gastos ou um caminho.").foregroundStyle(Tema.secundario)
                ForEach(Self.sugestoes, id: \.self) { sugestao in
                    Button { perguntar(sugestao) } label: {
                        Text(sugestao)
                            .foregroundStyle(Tema.acao)
                            .padding(.horizontal, 16)
                            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                            .background(Tema.cartao, in: .rect(cornerRadius: 14))
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        ForEach(conversa.falas) { fala in
            FalaView(
                fala: fala, acordando: conversa.acordando,
                abrir: { acao in Task { await abrir(acao, pelaPessoa: true) } },
                enviarComando: { Task { await conversa.enviarComando(da: fala.id) } },
                repetir: conversa.podePerguntar && !conversa.pensando ? { Task { await seguir(await conversa.perguntarDeNovo(fala)) } } : nil
            )
            .id(fala.id)
        }
    }

    private var campo: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("Pergunte ao Bino", text: $texto, axis: .vertical)
                .lineLimit(1...4)
                .focused($digitando)
                .submitLabel(.send)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(Tema.cartao, in: .rect(cornerRadius: 22))
                .onChange(of: texto) { _, novo in
                    // Num campo de várias linhas, a tecla de enviar chega como quebra de linha.
                    if novo.hasSuffix("\n") {
                        texto = String(novo.dropLast())
                        enviar()
                    } else if novo.count > PerguntaAoBino.limite {
                        texto = String(novo.prefix(PerguntaAoBino.limite))
                    }
                }
            Button(action: enviar) {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.largeTitle)
                    .foregroundStyle(podeEnviar ? Tema.acao : Tema.secundario)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .disabled(!podeEnviar)
            .accessibilityLabel("Perguntar")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Tema.fundo)
    }

    private var podeEnviar: Bool { !conversa.pensando && !texto.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private func enviar() {
        guard podeEnviar else { return }
        let pergunta = texto
        texto = ""
        perguntar(pergunta)
    }

    private func perguntar(_ pergunta: String) {
        digitando = false
        Task { await seguir(await conversa.perguntar(pergunta)) }
    }

    private func seguir(_ acao: AcaoDoBino?) async {
        switch conversa.falas.last?.resultado {
        case .veio(let r): AccessibilityNotification.Announcement(r.resposta).post()
        case .problema(let p): AccessibilityNotification.Announcement(p).post()
        case .esperando, nil: break
        }
        if let acao { await abrir(acao, pelaPessoa: false) }
    }

    /// Voltar ao Início fecharia a conversa com a resposta na tela, então isso espera o toque.
    private func abrir(_ acao: AcaoDoBino, pelaPessoa: Bool) async {
        guard aberta == nil else { return }
        switch acao {
        case .abastecimento(let litros, let preco, let combustivel):
            if modelo.abastecimentos.dados == nil { await modelo.abastecimentos.atualizar() }
            guard aberta == nil else { return }
            // Sem permissão, a tela de abastecimento explica onde liberar.
            aberta = modelo.abastecimentos.podeRegistrar
                ? .abastecer(.init(litros: litros, preco: preco, combustivel: combustivel.flatMap(EstadoDoCarro.Combustivel.init(chave:)) ?? modelo.estado?.combustivel))
                : .abastecimentos
        case .destino(let busca): aberta = .destino(.busca(busca))
        case .favorito(let favorito): aberta = .destino(.favorito(favorito))
        case .abrirTela(.combustivel): aberta = .abastecimentos
        case .abrirTela(.destino): aberta = .destino(nil)
        case .abrirTela(.ajustes): aberta = .conexao
        case .abrirTela(.inicio), .abrirTela(.viagens), .abrirTela(.manutencao): if pelaPessoa { fechar() }
        case .comando: break
        }
    }
}

private struct FalaView: View {
    let fala: ModeloDaConversa.Fala
    let acordando: Bool
    let abrir: (AcaoDoBino) -> Void
    let enviarComando: () -> Void
    let repetir: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: fala.pergunta)
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Tema.botao, in: .rect(cornerRadius: 18))
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.leading, 40)
                .accessibilityLabel("Você: \(fala.pergunta)")
            VStack(alignment: .leading, spacing: 10) { resultado }
                .padding(14)
                .background(Tema.cartao, in: .rect(cornerRadius: 18))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private var resultado: some View {
        switch fala.resultado {
        case .esperando:
            HStack(spacing: 10) {
                ProgressView()
                Text(acordando ? "Acordando o Bino. Leva uns 12 segundos." : "Pensando").foregroundStyle(Tema.secundario)
            }
            .accessibilityElement(children: .combine)
        case .veio(let r):
            // Texto puro: o que vem do servidor não vira link nem formatação.
            Text(verbatim: r.resposta.isEmpty ? "Pronto." : r.resposta).textSelection(.enabled)
            if let site = r.site { Text(verbatim: "Fonte: \(site)").font(.footnote).foregroundStyle(Tema.secundario) }
            if r.podeErrar {
                Text("O Bino pode errar. Confira o que for importante.").font(.footnote).foregroundStyle(Tema.secundario)
            }
            if case .comando(_, let texto) = r.acao {
                ComandoView(texto: texto, envio: fala.comando, enviar: enviarComando)
            } else if let acao = r.acao {
                Button(acao.titulo) { abrir(acao) }.buttonStyle(.bordered).foregroundStyle(Tema.acao)
            }
        case .problema(let mensagem):
            Label(mensagem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Tema.perigo)
            if let repetir { Button("Perguntar de novo", action: repetir).buttonStyle(.bordered).foregroundStyle(Tema.acao) }
        }
    }
}

private struct ComandoView: View {
    let texto: String
    let envio: ModeloDaConversa.EnvioDeComando
    let enviar: () -> Void

    private var andamento: String? {
        switch envio {
        case .parado: nil
        case .enviando: "Enviando"
        case .aguardando: ComandoEnviado.Estado.aguardando.texto
        case .terminou(let estado): estado.texto
        case .problema(let mensagem): mensagem
        }
    }

    private var podeEnviar: Bool {
        switch envio {
        case .enviando, .aguardando, .terminou(.feito): false
        default: true
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: texto).fontWeight(.semibold)
            if let andamento { Text(verbatim: andamento).font(.subheadline).foregroundStyle(Tema.secundario) }
            if podeEnviar {
                Button("Enviar para a central", action: enviar).buttonStyle(.bordered).foregroundStyle(Tema.acao)
            }
        }
        .onChange(of: andamento) { _, novo in if let novo { AccessibilityNotification.Announcement(novo).post() } }
    }
}

private extension AcaoDoBino {
    var titulo: String {
        switch self {
        case .abastecimento: "Conferir abastecimento"
        case .destino, .favorito, .abrirTela(.destino): "Abrir Enviar destino"
        case .abrirTela(.combustivel): "Abrir Abastecimento"
        case .abrirTela(.ajustes): "Abrir Conexão"
        case .abrirTela(.inicio), .abrirTela(.viagens), .abrirTela(.manutencao): "Ver no Início"
        case .comando: "Enviar para a central"
        }
    }
}
