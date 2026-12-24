import SwiftUI

struct ConexaoView: View {
    let modelo: ModeloDoInicio
    @Environment(\.dismiss) private var fechar
    @Environment(\.openURL) private var abrir
    @State private var servidor = ""
    @State private var codigo = ""
    @FocusState private var digitandoCodigo: Bool
    @State private var enderecoCompleto = ""
    @State private var problema: String?
    @State private var cameraAberta = false
    @State private var cameraNegada = false
    @State private var convite: ConviteDeLigacao?
    @State private var confirmarConvite = false
    @State private var confirmarDesconexao = false

    private var ligado: Bool { modelo.modo != .exemplo }

    var body: some View {
        NavigationStack {
            ScrollViewReader { rolagem in
                Form {
                    if let problema {
                        Section {
                            Label(problema, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Tema.perigo)
                            if cameraNegada {
                                Button("Abrir Ajustes") { URL(string: UIApplication.openSettingsURLString).map { abrir($0) } }
                            }
                        }
                        .id("problema")
                    }
                    if modelo.ligando {
                        Section { HStack { Text("Ligando ao carro"); Spacer(); ProgressView() } }
                    }
                    if modelo.temPendente { pendente }
                    Group {
                        qr
                        digitado
                        avancado
                        if ligado {
                            Section {
                                Button("Desconectar do carro", role: .destructive) { confirmarDesconexao = true }
                            }
                        }
                    }
                    .disabled(modelo.ligando)
                }
                .onChange(of: problema) { if problema != nil { withAnimation { rolagem.scrollTo("problema") } } }
            }
            .navigationTitle("Ligar ao carro")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Fechar") { fechar() } }
            }
            .alert("Ligar a este servidor?", isPresented: $confirmarConvite, presenting: convite) { convite in
                Button("Ligar") { ligar { try await modelo.ligar(convite: convite) } }
                Button("Cancelar", role: .cancel) {}
            } message: { convite in
                Text("\(convite.servidor)\n\nConfira se é o endereço do seu painel.")
            }
            .confirmationDialog("Desconectar do carro?", isPresented: $confirmarDesconexao, titleVisibility: .visible) {
                Button("Desconectar", role: .destructive, action: desligar)
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("O endereço e a última leitura serão apagados deste iPhone.")
            }
        }
        .tint(Tema.acao)
        .onAppear { if servidor.isEmpty { servidor = modelo.ultimoServidor } }
        .onDisappear {
            cameraAberta = false
            enderecoCompleto = ""
            codigo = ""
        }
    }

    private var pendente: some View {
        Section {
            Button("Testar de novo") { ligar { try await modelo.testarPendente() } }.disabled(modelo.ligando)
        } header: {
            Text("Falta testar")
        } footer: {
            Text("Um endereço novo está guardado, mas o painel ainda não respondeu com ele.")
        }
    }

    private var qr: some View {
        Section {
            if cameraAberta {
                LeitorDeQR(aoLer: leu, aoFalhar: semCamera)
                    .frame(height: 300)
                    .listRowInsets(EdgeInsets())
                Button("Cancelar leitura") { cameraAberta = false }
            } else {
                Button(action: abrirCamera) {
                    Label("Ler QR Code", systemImage: "qrcode.viewfinder").font(.headline)
                }
            }
        } footer: {
            Text("No painel do carro, abra Ajustes > Conexões > Ligar celular.")
        }
    }

    private var digitado: some View {
        Section {
            TextField("carro.exemplo.com", text: $servidor)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .accessibilityLabel("Endereço do painel")
            TextField("ABCD-EFGH", text: $codigo)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .keyboardType(.asciiCapable)
                .monospaced()
                .accessibilityLabel("Código de 8 letras ou números")
                .focused($digitandoCodigo)
                // Formatar a cada tecla perderia letras de quem digita rápido.
                .onChange(of: digitandoCodigo) { if !digitandoCodigo { codigo = ConviteDeLigacao.formatar(codigo) } }
                .submitLabel(.go)
                .onSubmit(ligarPeloCodigo)
            Button("Ligar", action: ligarPeloCodigo).disabled(servidor.isEmpty || codigo.isEmpty)
        } header: {
            Text("Digitar código")
        } footer: {
            Text("O código aparece no painel, junto do QR Code. Ele vale uma vez só.")
        }
    }

    private var avancado: some View {
        Section {
            DisclosureGroup("Opção avançada") {
                SecureField("Endereço completo", text: $enderecoCompleto)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .submitLabel(.go)
                    .onSubmit(ligarPeloEndereco)
                Button("Testar e salvar", action: ligarPeloEndereco).disabled(enderecoCompleto.isEmpty)
            }
        } footer: {
            Text("Cole o endereço que abre o painel. Ele funciona como uma senha: fica só neste iPhone e não vai para o iCloud nem para o Watch.")
        }
    }

    private func abrirCamera() {
        problema = nil
        cameraNegada = false
        #if DEBUG
        // O simulador não tem câmera: nos testes, o texto do QR vem do ambiente.
        if let texto = ProcessInfo.processInfo.environment["BINO_QR_DE_TESTE"] { return leu(texto) }
        #endif
        Task {
            switch await LeitorDeQR.pedirAcesso() {
            case .liberado: cameraAberta = true
            case .semCamera: semCamera()
            case .negado:
                cameraNegada = true
                mostrar("O app está sem acesso à câmera. Libere nos Ajustes ou digite o código.")
            }
        }
    }

    private func semCamera() {
        cameraAberta = false
        mostrar("Não consegui usar a câmera. Digite o código que aparece no painel.")
    }

    private func leu(_ texto: String) {
        cameraAberta = false
        do {
            convite = try ConviteDeLigacao(qr: texto)
            confirmarConvite = true
        } catch {
            mostrar(error.mensagem)
        }
    }

    private func ligarPeloCodigo() {
        do {
            let convite = try ConviteDeLigacao(servidor: servidor, codigo: codigo)
            ligar { try await modelo.ligar(convite: convite) }
        } catch {
            mostrar(error.mensagem)
        }
    }

    private func ligarPeloEndereco() {
        let texto = enderecoCompleto
        ligar { try await modelo.ligar(texto: texto) }
    }

    private func ligar(_ acao: @escaping @MainActor () async throws -> Void) {
        guard !modelo.ligando else { return }
        problema = nil
        cameraNegada = false
        cameraAberta = false
        Task {
            do {
                try await acao()
                fechar()
            } catch let erro as EnderecoDoPainel.Invalido {
                mostrar(erro.mensagem)
            } catch let erro as ErroDoPainel {
                mostrar(erro.mensagem)
            } catch let erro as ErroDaLigacao {
                mostrar(erro.mensagem)
            } catch {
                // Só sobra o cancelamento, quando já há uma ligação em andamento.
            }
        }
    }

    private func desligar() {
        Task {
            do {
                try await modelo.desligar()
                fechar()
            } catch {
                mostrar("Não consegui apagar o endereço. Tente de novo.")
            }
        }
    }

    private func mostrar(_ mensagem: String) {
        problema = mensagem
        AccessibilityNotification.Announcement(mensagem).post()
    }
}
