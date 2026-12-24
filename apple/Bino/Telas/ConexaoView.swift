import SwiftUI

/// Ajustes de quem já está conectado.
struct ConexaoView: View {
    let modelo: ModeloDoInicio
    @Environment(\.dismiss) private var fechar
    @State private var nome = ""
    @State private var problema: String?
    @State private var conectando = false
    @State private var confirmarDesconexao = false

    var body: some View {
        NavigationStack {
            Form {
                if let problema {
                    Section { Label(problema, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Tema.perigo) }
                }
                if let perfil = modelo.perfil {
                    Section {
                        Text(verbatim: perfil.frase)
                        if perfil.dono == true { Text("Dono do carro") }
                    } header: {
                        Text("Perfil")
                    } footer: {
                        Text("Viagens, direção, gastos e destinos são só deste perfil.")
                    }
                }
                Section {
                    TextField("Nome do carro", text: $nome).submitLabel(.done).onSubmit { modelo.darNome(nome) }
                } header: {
                    Text("Nome do carro")
                } footer: {
                    Text("Aparece no Início e no Apple Watch.")
                }
                Section {
                    NavigationLink("Ferramentas do Bino") { FerramentasView(cadastro: modelo.ferramentas) }
                }
                Section {
                    if modelo.temPendente {
                        Button("Testar de novo") { ligar { try await modelo.testarPendente() } }
                    }
                    Button("Conectar de novo") { conectando = true }
                    Button("Desconectar do carro", role: .destructive) { confirmarDesconexao = true }
                } footer: {
                    if modelo.temPendente { Text("Um acesso novo está guardado, mas o painel ainda não respondeu com ele.") }
                }
                .disabled(modelo.ligando)
            }
            .navigationTitle("Conexão")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Fechar") { fechar() } }
            }
            .confirmationDialog("Desconectar do carro?", isPresented: $confirmarDesconexao, titleVisibility: .visible) {
                Button("Desconectar", role: .destructive, action: desligar)
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("O acesso, o nome e a última leitura serão apagados deste iPhone.\(modelo.abastecimentos.fila.isEmpty ? "" : " Os abastecimentos que falta enviar também.")")
            }
            .sheet(isPresented: $conectando) { ConectarView(modelo: modelo) }
        }
        .tint(Tema.acao)
        .onAppear { nome = modelo.nomeDoCarro ?? "" }
        // Fechar também guarda: quem mudou o nome não precisa tocar em "OK" no teclado.
        .onDisappear { if modelo.modo == .ligado, nome != modelo.nomeDoCarro ?? "" { modelo.darNome(nome) } }
    }

    private func ligar(_ acao: @escaping @MainActor () async throws -> Void) {
        problema = nil
        Task {
            do {
                try await acao()
                fechar()
            } catch {
                mostrar(mensagemDeLigacao(error))
            }
        }
    }

    private func desligar() {
        Task {
            do {
                try await modelo.desligar()
                fechar()
            } catch {
                mostrar("Não consegui apagar o acesso. Tente de novo.")
            }
        }
    }

    private func mostrar(_ mensagem: String?) {
        guard let mensagem else { return }
        problema = mensagem
        AccessibilityNotification.Announcement(mensagem).post()
    }
}
