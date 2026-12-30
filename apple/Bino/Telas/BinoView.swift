import MessageUI
import SwiftUI

/// Conversa por texto ou voz. As ações do Bino só abrem telas preenchidas: salvar e enviar são sempre da pessoa.
struct BinoView: View {
    let modelo: ModeloDoInicio
    let conversa: ModeloDaConversa
    let navegacao: Navegacao
    @Environment(\.dismiss) private var fechar
    @Environment(\.scenePhase) private var fase
    @Environment(\.openURL) private var abrirLink
    @State private var texto = ""
    @State private var aberta: Aberta?
    @State private var voz = OuvinteDeVoz()
    @State private var locutor = Locutor()
    @FocusState private var digitando: Bool

    private static let sugestoes = ["Preciso abastecer?", "Quanto gastei esta semana?", "Como está o carro?", "Me leva para casa"]

    private enum Aberta: Identifiable {
        case abastecer(RascunhoDeAbastecimento), abastecimentos, destino(EnviarDestinoView.Pedido?, ModoDaRota?), ferramentas, direcao, email(EmailPreparado)

        var id: String {
            switch self {
            case .abastecer: "abastecer"
            case .abastecimentos: "abastecimentos"
            case .destino: "destino"
            case .ferramentas: "ferramentas"
            case .direcao: "direcao"
            case .email: "email"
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
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { aberta = .ferramentas } label: { Image(systemName: "slider.horizontal.3") }.accessibilityLabel("Ajustes do Bino")
                }
                ToolbarItem(placement: .primaryAction) {
                    Button { fechar() } label: { Image(systemName: "xmark") }.accessibilityLabel("Fechar")
                }
            }
            .safeAreaInset(edge: .bottom) { if conversa.podePerguntar { campo } }
            .sheet(item: $aberta) { tela in
                switch tela {
                case .abastecer(let rascunho): RegistrarAbastecimentoView(modelo: modelo.abastecimentos, rascunho: rascunho)
                case .abastecimentos:
                    Folha { AbastecimentoView(modelo: modelo.abastecimentos, estado: modelo.estado, acessoRecusado: modelo.erro == .recusado, soMeus: modelo.soMeus) }
                case .destino(let pedido, let modo):
                    if let destinos = modelo.destinos {
                        EnviarDestinoView(modelo: destinos, acessoRecusado: modelo.erro == .recusado, pedido: pedido, modoPedido: modo, rota: modelo.agora?.rota(em: .now))
                    }
                case .email(let email): EscreverEmailView(email: email).ignoresSafeArea()
                case .direcao:
                    if let direcao = modelo.direcao { Folha { DirecaoView(modelo: direcao, acessoRecusado: modelo.erro == .recusado, soMeus: modelo.soMeus, eu: modelo.perfil?.nomeLimpo) } }
                case .ferramentas:
                    Folha { FerramentasView(cadastro: modelo.ferramentas) }
                }
            }
        }
        .tint(Tema.acao)
        // O Bino é sempre escuro, mesmo com o app claro.
        .preferredColorScheme(.dark)
        .task(id: fase) { if fase == .active { await conversa.atualizar() } }
        .onChange(of: fase) { _, nova in if nova == .background { calar() } }
        .onDisappear { calar() }
    }

    @ViewBuilder private var conteudo: some View {
        if conversa.semRota, modelo.erro != .recusado {
            ContentUnavailableView("Em breve", systemImage: "bubble.left.and.text.bubble.right", description: Text("O painel do carro ainda não tem esta parte."))
        } else if let erro = conversa.erro {
            Aviso(texto: erro.mensagem, cor: Tema.perigo)
            Button("Tentar de novo") { Task { await conversa.atualizar() } }.buttonStyle(.bordered).buttonBorderShape(.capsule).foregroundStyle(Tema.acao)
        } else if conversa.situacao == nil {
            ProgressView("Consultando o painel").frame(maxWidth: .infinity).padding(.top, 60)
        }
        if conversa.semPermissao {
            Bloco(titulo: "Para perguntar por aqui") {
                Text("Com o carro parado, abra no painel Ajustes > Conexões > Celulares e ligue \"perguntas ao Bino\" neste iPhone.")
                    .foregroundStyle(Tema.secundario)
                Button("Já liguei") { Task { await conversa.atualizar() } }.buttonStyle(.bordered).buttonBorderShape(.capsule).foregroundStyle(Tema.acao)
            }
        }
        if conversa.comIA, !modelo.ferramentas.semResposta.isEmpty { AceiteDaIA(cadastro: modelo.ferramentas) }
        if conversa.falas.isEmpty, conversa.podePerguntar {
            Text("Pergunte sobre o carro, a agenda, o clima ou um caminho.").font(.title2.weight(.medium)).foregroundStyle(Tema.secundario)
        }
        ForEach(conversa.falas) { fala in
            FalaView(
                fala: fala, acordando: conversa.acordando,
                abrir: { acao in Task { await abrir(acao, pelaPessoa: true) } },
                enviarComando: { Task { await conversa.enviarComando(da: fala.id) } },
                salvar: { r in Task { await conversa.salvar(r, da: fala.id) } },
                conectar: { aberta = .ferramentas },
                responderCartao: { conversa.responderCartao($0) },
                repetir: conversa.podePerguntar && !conversa.pensando ? { Task { await seguir(await conversa.perguntarDeNovo(fala)) } } : nil
            )
            .id(fala.id)
        }
    }

    private var estadoDaLinha: LinhaDoBino.Estado {
        if voz.ouvindo { .ouvindo } else if locutor.falando { .falando } else if conversa.pensando { .pensando } else { .parado }
    }

    private var campo: some View {
        VStack(spacing: 10) {
            if let problema = voz.problema { Text(problema).font(.footnote).foregroundStyle(Tema.perigo) }
            if voz.ouvindo {
                Text(verbatim: voz.modo == .gravando ? "Ouvindo. A gravação vai só ao servidor do carro." : voz.texto.isEmpty ? "Pode falar." : voz.texto)
                    .foregroundStyle(voz.texto.isEmpty ? Tema.secundario : Tema.texto)
                    .multilineTextAlignment(.center)
            }
            LinhaDoBino(estado: estadoDaLinha)
            if voz.ouvindo {
                escuta
            } else {
                if locutor.falando { Button("Parar de falar") { locutor.parar() }.frame(minHeight: 44).foregroundStyle(Tema.acao) }
                if !digitando, !conversa.pensando { sugestoes }
                escrita
            }
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(Tema.fundo)
    }

    private var sugestoes: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(Self.sugestoes, id: \.self) { sugestao in
                    Button { perguntar(sugestao) } label: {
                        Text(sugestao)
                            .font(.subheadline)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .background(Tema.cartao, in: .capsule)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
        .scrollIndicators(.hidden)
    }

    private var escuta: some View {
        HStack {
            Button("Cancelar") { voz.cancelar() }.frame(minHeight: 52).foregroundStyle(Tema.acao)
            Spacer()
            BotaoRedondo(icone: "arrow.up") { voz.terminar() }.accessibilityLabel("Parar de ouvir e perguntar")
        }
        .padding(.horizontal, 16)
    }

    private var escrita: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("Pergunte ao Bino", text: $texto, axis: .vertical)
                .lineLimit(1...4)
                .focused($digitando)
                .submitLabel(.send)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(minHeight: 52)
                .background(Tema.cartao, in: .rect(cornerRadius: 26))
                .onChange(of: texto) { _, novo in
                    // Num campo de várias linhas, a tecla de enviar chega como quebra de linha.
                    if novo.hasSuffix("\n") {
                        texto = String(novo.dropLast())
                        enviar()
                    } else if novo.count > PerguntaAoBino.limite {
                        texto = String(novo.prefix(PerguntaAoBino.limite))
                    }
                }
            BotaoRedondo(icone: texto.isEmpty ? "mic.fill" : "arrow.up") { if texto.isEmpty { ouvir() } else { enviar() } }
                .disabled(!podeTocar)
                .accessibilityLabel(texto.isEmpty ? "Perguntar por voz" : "Perguntar")
        }
        .padding(.horizontal, 16)
    }

    private func ouvir() {
        digitando = false
        locutor.parar()
        Task {
            await voz.ouvir(servidorOuve: conversa.situacao?.voz == true) { ouvido in
                switch ouvido {
                case .texto(let t): perguntar(t, falada: true)
                case .audio(let a): Task { await seguir(await conversa.perguntar(audio: a)) }
                }
            }
        }
    }

    private var podeTocar: Bool { texto.isEmpty ? !conversa.pensando : podeEnviar }
    private var podeEnviar: Bool { !conversa.pensando && !texto.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private func enviar() {
        guard podeEnviar else { return }
        let pergunta = texto
        texto = ""
        perguntar(pergunta)
    }

    private func calar() {
        voz.cancelar()
        locutor.parar()
    }

    private func perguntar(_ pergunta: String, falada: Bool = false) {
        digitando = false
        voz.problema = nil
        locutor.parar()
        Task { await seguir(await conversa.perguntar(pergunta, falada: falada)) }
    }

    private func seguir(_ acao: AcaoDoBino?) async {
        let texto: String? = switch conversa.falas.last?.resultado {
        case .veio(let r): r.resposta
        case .local(let r): r.texto
        case .problema(let p): p
        case .esperando, nil: nil
        }
        // Com o VoiceOver ligado, só ele fala.
        if let texto, conversa.falas.last?.falada == true, !UIAccessibility.isVoiceOverRunning, fase == .active {
            locutor.falar(texto)
        } else if let texto {
            AccessibilityNotification.Announcement(texto).post()
        }
        if let acao { await abrir(acao, pelaPessoa: false) }
    }

    /// Mudar de aba fecha a conversa com a resposta na tela, então isso espera o toque.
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
        case .destino(let busca, let modo): aberta = .destino(.busca(busca), modo)
        case .favorito(let favorito, let modo): aberta = .destino(.favorito(favorito), modo)
        case .abrirTela(.combustivel): aberta = .abastecimentos
        case .abrirTela(.destino): aberta = .destino(nil, nil)
        case .abrirTela(.direcao): aberta = .direcao
        case .abrirTela(.inicio), .abrirTela(.viagens), .abrirTela(.manutencao), .abrirTela(.ajustes):
            guard pelaPessoa else { return }
            switch acao {
            case .abrirTela(.viagens): navegacao.aba = .viagens
            case .abrirTela(.manutencao): navegacao.abrirNoCarro(.saude)
            case .abrirTela(.ajustes): navegacao.aba = .ajustes
            default: navegacao.aba = .inicio
            }
            fechar()
        case .email(let email):
            if MFMailComposeViewController.canSendMail() { aberta = .email(email) } else if let link = email.link { abrirLink(link) }
        case .comando: break
        }
    }
}

private struct BotaoRedondo: View {
    let icone: String
    let acao: () -> Void
    @Environment(\.isEnabled) private var ativo

    var body: some View {
        Button(action: acao) {
            Image(systemName: icone)
                .font(.system(size: 21, weight: .semibold))
                .foregroundStyle(ativo ? .white : Tema.secundario)
                .frame(width: 52, height: 52)
                .background(ativo ? Tema.botao : Tema.trilho, in: .circle)
        }
        .buttonStyle(.plain)
    }
}

private struct FalaView: View {
    let fala: ModeloDaConversa.Fala
    let acordando: Bool
    let abrir: (AcaoDoBino) -> Void
    let enviarComando: () -> Void
    let salvar: (RascunhoDaFerramenta) -> Void
    let conectar: () -> Void
    let responderCartao: (RespostaDoCartao) -> Void
    let repetir: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(verbatim: fala.pergunta)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Tema.trilho, in: .rect(cornerRadius: 18))
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.leading, 40)
                .accessibilityLabel("Você: \(fala.pergunta)")
            VStack(alignment: .leading, spacing: 12) { resultado }
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Resposta curta fica grande; a longa, num tamanho que ainda cabe na tela.
    private static func letra(_ texto: String) -> Font { texto.count <= 140 ? .title.weight(.medium) : texto.count <= 320 ? .title3 : .body }

    @ViewBuilder private var resultado: some View {
        switch fala.resultado {
        case .esperando:
            if let pedido = fala.confirmacao { CartaoDoServico(pedido: pedido, responder: responderCartao) } else { Text(fala.andamento ?? (acordando ? "Acordando o Bino. Leva uns 12 segundos." : "Pensando")).foregroundStyle(Tema.secundario) }
        case .veio(let r):
            // Texto puro: o que vem do servidor não vira link nem formatação.
            Text(verbatim: r.resposta.isEmpty ? "Pronto." : r.resposta).font(Self.letra(r.resposta)).textSelection(.enabled)
            if let ferramenta = r.ferramenta {
                Text("Usei \(ferramenta)").font(.footnote).foregroundStyle(Tema.secundario)
            }
            if let site = r.site { Text(verbatim: "Fonte: \(site)").font(.footnote).foregroundStyle(Tema.secundario) }
            if r.podeErrar {
                Text("O Bino pode errar. Confira o que for importante.").font(.footnote).foregroundStyle(Tema.secundario)
            }
            botaoDaAcao
            avisoSemIA
        case .local(let r):
            // Texto puro: título de evento ou de lista não vira link nem ação.
            Text(verbatim: r.texto).font(Self.letra(r.texto)).foregroundStyle(r.falhou ? Tema.perigo : Tema.texto).textSelection(.enabled)
            if let rascunho = r.rascunho { RascunhoView(rascunho: rascunho, salvamento: fala.salvamento, salvar: salvar) }
            if r.faltaConectar {
                Button("Abrir Ajustes do Bino", action: conectar).buttonStyle(.bordered).buttonBorderShape(.capsule).foregroundStyle(Tema.acao)
                if let repetir { Button("Já conectei", action: repetir).buttonStyle(.bordered).buttonBorderShape(.capsule).foregroundStyle(Tema.acao) }
            } else if !r.ferramenta.isEmpty {
                Text("Usei \(r.ferramenta)\(r.fonte.map { ". Dados: \($0)" } ?? "")").font(.footnote).foregroundStyle(Tema.secundario)
            }
            if r.ia, !r.falhou { Text("O Bino pode errar. Confira o que for importante.").font(.footnote).foregroundStyle(Tema.secundario) }
            botaoDaAcao
            avisoSemIA
        case .problema(let mensagem):
            Label(mensagem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Tema.perigo)
            if let repetir { Button("Perguntar de novo", action: repetir).buttonStyle(.bordered).buttonBorderShape(.capsule).foregroundStyle(Tema.acao) }
        }
    }
}

private extension FalaView {
    @ViewBuilder var botaoDaAcao: some View {
        if case .comando(_, let texto) = fala.acao {
            ComandoView(texto: texto, envio: fala.comando, enviar: enviarComando)
        } else if let acao = fala.acao {
            Button(acao.titulo) { abrir(acao) }.buttonStyle(.bordered).buttonBorderShape(.capsule).foregroundStyle(Tema.acao)
        }
    }

    @ViewBuilder var avisoSemIA: some View {
        if let aviso = fala.aviso { Text(aviso).font(.footnote).foregroundStyle(Tema.secundario) }
    }
}

/// Para quem conectou uma ferramenta pessoal antes de a IA existir.
private struct AceiteDaIA: View {
    let cadastro: CadastroDeFerramentas

    var body: some View {
        let nomes = cadastro.semResposta.map(\.nome).formatted(.list(type: .and).locale(Locale(identifier: "pt_BR")))
        Bloco(titulo: "A IA do Bino pode usar \(nomes)?") {
            Text(TextosDaIA.explicacao).foregroundStyle(Tema.secundario)
            Button { responder(true) } label: { Text("Permitir").foregroundStyle(.white) }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule).tint(Tema.botao)
            Button("Não permitir") { responder(false) }.buttonStyle(.bordered).buttonBorderShape(.capsule).foregroundStyle(Tema.acao)
        }
    }

    private func responder(_ sim: Bool) { for f in cadastro.semResposta { cadastro.responderAceite(sim, para: f) } }
}

/// O cartão já vem preenchido, e a pessoa ajusta antes de salvar.
private struct RascunhoView: View {
    @State var rascunho: RascunhoDaFerramenta
    let salvamento: ModeloDaConversa.Salvamento
    let salvar: (RascunhoDaFerramenta) -> Void

    private var fechado: Bool { salvamento == .salvo || salvamento == .salvando }
    private var pronto: Bool {
        !rascunho.titulo.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (rascunho.tipo == .lembrete || rascunho.quando != nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Group {
                TextField("Título", text: $rascunho.titulo, axis: .vertical).textFieldStyle(.roundedBorder)
                if let lista = rascunho.lista { Text(verbatim: "Lista: \(lista)").font(.subheadline).foregroundStyle(Tema.secundario) }
                if let quando = rascunho.quando {
                    DatePicker("Quando", selection: Binding { quando } set: { rascunho.quando = $0 }, displayedComponents: rascunho.temHora ? [.date, .hourAndMinute] : .date)
                        .environment(\.locale, Locale(identifier: "pt_BR"))
                    Toggle(rascunho.tipo == .evento ? "Com horário" : "Avisar no horário", isOn: $rascunho.temHora)
                } else {
                    Button("Escolher dia") { rascunho.quando = Calendar.current.date(bySetting: .minute, value: 0, of: .now) }.foregroundStyle(Tema.acao)
                }
            }
            .disabled(fechado)
            switch salvamento {
            case .salvo:
                Label(rascunho.tipo == .evento ? "Salvo no Calendário." : "Salvo em Lembretes.", systemImage: "checkmark.circle.fill").foregroundStyle(Tema.ok)
            case .salvando: ProgressView()
            case .parado, .problema:
                if case .problema(let p) = salvamento { Text(p).foregroundStyle(Tema.perigo) }
                Button { salvar(rascunho) } label: { Text("Salvar").foregroundStyle(pronto ? .white : Tema.secundario) }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule).tint(Tema.botao).disabled(!pronto)
            }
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
                Button("Enviar para a central", action: enviar).buttonStyle(.bordered).buttonBorderShape(.capsule).foregroundStyle(Tema.acao)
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
        case .abrirTela(.ajustes): "Abrir Ajustes"
        case .abrirTela(.direcao): "Abrir Direção"
        case .abrirTela(.inicio): "Ver no Início"
        case .abrirTela(.viagens): "Ver viagens"
        case .abrirTela(.manutencao): "Ver a saúde do carro"
        case .comando: "Enviar para a central"
        case .email: "Escrever email"
        }
    }
}
