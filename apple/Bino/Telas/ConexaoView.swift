import SwiftUI

struct ConexaoView: View {
    let modelo: ModeloDoInicio
    @Environment(\.dismiss) private var fechar
    @State private var texto = ""
    @State private var problema: String?
    @State private var teste: Task<Void, Never>?
    @State private var confirmarDesconexao = false

    private var ligado: Bool { modelo.modo != .exemplo }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("Endereço do painel", text: $texto)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .submitLabel(.go)
                        .onSubmit(testar)
                        .disabled(teste != nil)
                    Button(action: testar) {
                        HStack {
                            Text(teste == nil ? "Testar e salvar" : "Testando")
                            if teste != nil { ProgressView() }
                        }
                    }
                    .disabled(teste != nil || texto.isEmpty)
                } header: {
                    Text(ligado ? "Trocar o endereço" : "Endereço do painel")
                } footer: {
                    Text("Cole o mesmo endereço que abre o painel do carro. Ele funciona como uma senha: fica guardado só neste iPhone e não vai para o iCloud nem para o Watch.")
                }

                if let problema {
                    Section {
                        Label(problema, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(Tema.perigo)
                    }
                }

                if ligado {
                    Section {
                        Button("Desconectar do carro", role: .destructive) { confirmarDesconexao = true }
                            .disabled(teste != nil)
                    }
                }
            }
            .navigationTitle("Ligar ao carro")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Fechar") { fechar() } }
            }
            .confirmationDialog("Desconectar do carro?", isPresented: $confirmarDesconexao, titleVisibility: .visible) {
                Button("Desconectar", role: .destructive, action: desligar)
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("O endereço e a última leitura serão apagados deste iPhone.")
            }
        }
        .tint(Tema.acao)
        .onDisappear {
            teste?.cancel()
            texto = ""
        }
    }

    private func testar() {
        guard teste == nil else { return }
        problema = nil
        teste = Task {
            defer { teste = nil }
            do {
                try await modelo.ligar(texto: texto)
                fechar()
            } catch let erro as EnderecoDoPainel.Invalido {
                mostrar(erro.mensagem)
            } catch let erro as ErroDoPainel {
                mostrar(erro.mensagem)
            } catch {
                // Só sobra o cancelamento, quando a tela fecha.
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
