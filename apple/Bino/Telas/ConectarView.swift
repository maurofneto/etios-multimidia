import SwiftUI

/// Conectar ao carro: câmera, código de 6 números se a pessoa preferir e, no fim, o nome do carro.
struct ConectarView: View {
    private enum Passo { case abrindo, leitor, codigo, semCamera, nome }

    let modelo: ModeloDoInicio
    @Environment(\.dismiss) private var fechar
    @Environment(\.openURL) private var abrir
    @State private var passo = Passo.abrindo
    @State private var cameraNegada = false
    @State private var lendo = true
    @State private var codigo = ""
    @State private var nome = "Etios"
    @State private var problema: String?
    @State private var convite: ConviteDeLigacao?
    @State private var confirmarConvite = false
    @FocusState private var digitando: Bool

    private var podeDigitar: Bool { modelo.servidorDeFabrica != nil }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    switch passo {
                    case .abrindo: ProgressView().padding(.top, 80)
                    case .leitor: leitor
                    case .codigo: digitado
                    case .semCamera: semCamera
                    case .nome: nomear
                    }
                }
                .padding(24)
                .frame(maxWidth: 480)
                .frame(maxWidth: .infinity)
            }
            .background(Tema.fundo.ignoresSafeArea())
            .foregroundStyle(Tema.texto)
            .navigationTitle(passo == .nome ? "Carro conectado" : "Conectar ao carro")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if passo != .nome {
                    ToolbarItem(placement: .cancellationAction) { Button("Fechar") { fechar() } }
                }
            }
            .alert("Este QR é de outro servidor", isPresented: $confirmarConvite, presenting: convite) { convite in
                Button("Conectar") { ligar { try await modelo.ligar(convite: convite) } }
                Button("Cancelar", role: .cancel) { lendo = true }
            } message: { convite in
                Text("\(convite.servidor)\n\nConecte só se você conhece este endereço.")
            }
        }
        .tint(Tema.acao)
        .interactiveDismissDisabled(modelo.ligando)
        .task { await abrirCamera() }
        // O campo perde o foco enquanto conecta; depois de um erro, o teclado volta.
        .onChange(of: modelo.ligando) { if !modelo.ligando, passo == .codigo { digitando = true } }
    }

    // MARK: Passos

    @ViewBuilder private var leitor: some View {
        Text("No painel do carro, abra Ajustes > Conexões > Ligar celular e aponte a câmera para o QR Code.")
            .multilineTextAlignment(.center)
        aviso
        Group {
            if modelo.ligando {
                ProgressView("Conectando")
            } else if lendo {
                camera
            } else {
                Button("Ler de novo") { problema = nil; lendo = true }.buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 320)
        .background(Tema.cartao)
        .clipShape(.rect(cornerRadius: 20))
        if podeDigitar {
            Button { mudar(para: .codigo) } label: {
                Text("Digitar código").frame(maxWidth: .infinity, minHeight: 34)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .disabled(modelo.ligando)
        }
    }

    @ViewBuilder private var camera: some View {
        #if DEBUG
        // O simulador não tem câmera: nos testes, o texto do QR vem do ambiente.
        if let texto = Self.qrDeTeste {
            Button("Simular leitura") { leu(texto) }.frame(maxWidth: .infinity, minHeight: 320).background(.black)
        } else {
            LeitorDeQR(aoLer: leu, aoFalhar: falhouCamera)
        }
        #else
        LeitorDeQR(aoLer: leu, aoFalhar: falhouCamera)
        #endif
    }

    @ViewBuilder private var digitado: some View {
        Text("Digite o código de 6 números que aparece no painel do carro.")
            .multilineTextAlignment(.center)
        aviso
        CaixasDoCodigo(codigo: $codigo, digitando: $digitando).disabled(modelo.ligando)
        BotaoPrincipal(titulo: "Conectar", ocupado: modelo.ligando) { ligar { try await modelo.ligar(codigo: codigo) } }
            .disabled(codigo.count < ConviteDeLigacao.tamanhoDigitado || modelo.ligando)
        if cameraNegada {
            Text("Para ler o QR Code, libere a câmera nos Ajustes.")
                .font(.footnote)
                .foregroundStyle(Tema.secundario)
            botaoDosAjustes
        }
    }

    /// Sem câmera e sem servidor de fábrica, não há como digitar o código.
    @ViewBuilder private var semCamera: some View {
        Text(cameraNegada ? "Libere a câmera nos Ajustes para ler o QR Code do painel." : "Não consegui usar a câmera para ler o QR Code.")
            .multilineTextAlignment(.center)
        if cameraNegada { botaoDosAjustes }
    }

    @ViewBuilder private var nomear: some View {
        Text("Dê um nome para o carro")
            .font(.title2.bold())
            .multilineTextAlignment(.center)
            .accessibilityAddTraits(.isHeader)
        TextField("Nome do carro", text: $nome)
            .font(.title3)
            .padding(16)
            .background(Tema.cartao, in: .rect(cornerRadius: 14))
            .submitLabel(.done)
            .onSubmit(salvarNome)
        BotaoPrincipal(titulo: "Salvar", acao: salvarNome)
        Button("Pular") { fechar() }.foregroundStyle(Tema.acao).frame(minHeight: 44)
        Text("O nome fica neste iPhone e no Apple Watch. Dá para mudar depois em Conexão.")
            .font(.footnote)
            .foregroundStyle(Tema.secundario)
            .multilineTextAlignment(.center)
    }

    @ViewBuilder private var aviso: some View {
        if let problema {
            Label(problema, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(Tema.perigo)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        if modelo.temPendente {
            Button("Testar de novo") { ligar { try await modelo.testarPendente() } }
                .buttonStyle(.bordered)
                .disabled(modelo.ligando)
        }
    }

    private var botaoDosAjustes: some View {
        Button("Abrir Ajustes") { URL(string: UIApplication.openSettingsURLString).map { abrir($0) } }.buttonStyle(.bordered)
    }

    // MARK: Ações

    #if DEBUG
    private static var qrDeTeste: String? { ProcessInfo.processInfo.environment["BINO_QR_DE_TESTE"] }
    #endif

    private func abrirCamera() async {
        guard passo == .abrindo else { return }
        #if DEBUG
        if Self.qrDeTeste != nil { return passo = .leitor }
        #endif
        switch await LeitorDeQR.pedirAcesso() {
        case .liberado: passo = .leitor
        case .semCamera: falhouCamera()
        case .negado:
            cameraNegada = true
            falhouCamera()
        }
    }

    private func falhouCamera() { mudar(para: podeDigitar ? .codigo : .semCamera) }

    private func mudar(para novo: Passo) {
        problema = nil
        passo = novo
        digitando = novo == .codigo
    }

    private func leu(_ texto: String) {
        lendo = false
        do {
            let lido = try ConviteDeLigacao(qr: texto)
            if modelo.precisaConfirmar(lido) {
                convite = lido
                confirmarConvite = true
            } else {
                ligar { try await modelo.ligar(convite: lido) }
            }
        } catch {
            mostrar(error)
        }
    }

    private func ligar(_ acao: @escaping @MainActor () async throws -> Void) {
        guard !modelo.ligando else { return }
        problema = nil
        Task {
            do {
                try await acao()
                conectou()
            } catch ErroDaLigacao.guardadoSemTeste where !modelo.temPendente {
                // Primeira ligação sem rede: o acesso já ficou em uso, e o Início mostra o erro.
                conectou()
            } catch {
                if error as? ErroDaLigacao == .codigoRecusado { codigo = "" }
                mostrar(error)
            }
        }
    }

    private func conectou() {
        digitando = false
        if modelo.nomeDoCarro == nil { passo = .nome } else { fechar() }
    }

    private func salvarNome() {
        modelo.darNome(nome)
        fechar()
    }

    private func mostrar(_ erro: any Error) {
        guard let mensagem = mensagemDeLigacao(erro) else { return }
        problema = mensagem
        AccessibilityNotification.Announcement(mensagem).post()
    }
}

/// Um campo de texto só, por baixo das caixas: colar, apagar e o VoiceOver funcionam como em qualquer campo.
private struct CaixasDoCodigo: View {
    @Binding var codigo: String
    var digitando: FocusState<Bool>.Binding
    @ScaledMetric(relativeTo: .title) private var altura = 60.0

    var body: some View {
        ZStack {
            HStack(spacing: 8) {
                ForEach(0..<ConviteDeLigacao.tamanhoDigitado, id: \.self) { i in
                    let atual = digitando.wrappedValue && i == min(codigo.count, ConviteDeLigacao.tamanhoDigitado - 1)
                    Text(i < codigo.count ? String(Array(codigo)[i]) : " ")
                        .font(.title.bold().monospacedDigit())
                        .minimumScaleFactor(0.4)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .frame(height: min(altura, 96))
                        .background(Tema.cartao, in: .rect(cornerRadius: 12))
                        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(atual ? Tema.acao : Tema.secundario, lineWidth: atual ? 3 : 1) }
                }
            }
            .accessibilityHidden(true)
            .allowsHitTesting(false)

            TextField("", text: $codigo)
                .keyboardType(.numberPad)
                .textContentType(.oneTimeCode)
                .foregroundStyle(.clear)
                .tint(.clear)
                .focused(digitando)
                .frame(maxWidth: .infinity)
                .frame(height: min(altura, 96))
                .contentShape(.rect)
                .accessibilityLabel("Código de 6 números")
                .onChange(of: codigo) {
                    // Digitar números não passa por aqui; só colar com espaços ou além de 6.
                    let limpo = ConviteDeLigacao.digitos(codigo)
                    if limpo != codigo { codigo = limpo }
                }
        }
    }
}
