import SwiftUI

/// A aba Ajustes. O que é do Bino fica dentro do Bino.
struct AjustesView: View {
    let modelo: ModeloDoInicio
    let conectar: () -> Void
    @AppStorage(Aparencia.chave) private var aparencia = Aparencia.escuro
    @State private var nome = ""
    @State private var problema: String?
    @State private var confirmarDesconexao = false

    private var ligado: Bool { modelo.modo != .exemplo }

    var body: some View {
        Form {
            if let problema {
                Section { Label(problema, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Tema.perigo) }.listRowBackground(Tema.cartao)
            }
            Group {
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
                if ligado {
                    Section {
                        TextField("Nome do carro", text: $nome).submitLabel(.done).onSubmit { modelo.darNome(nome) }
                    } header: {
                        Text("Nome do carro")
                    } footer: {
                        Text("Aparece no Início e no Apple Watch.")
                    }
                }
                EditorDeAtalhos()
                Section("Aparência") {
                    Picker("Aparência", selection: $aparencia) { ForEach(Aparencia.allCases) { Text($0.nome).tag($0) } }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                }
                Section {
                    LabeledContent("Avisar quando", value: "Em breve")
                } footer: {
                    Text("O que este iPhone pode fazer no carro muda no painel, em Ajustes > Conexões > Celulares.")
                }
                Section {
                    if modelo.temPendente {
                        Button("Testar de novo") { ligar { try await modelo.testarPendente() } }
                    }
                    Button(ligado ? "Ligar a outro carro" : "Conectar ao carro", action: conectar)
                    if ligado { Button("Desconectar do carro", role: .destructive) { confirmarDesconexao = true } }
                } footer: {
                    if modelo.temPendente { Text("Um acesso novo está guardado, mas o painel ainda não respondeu com ele.") }
                }
                .disabled(modelo.ligando)
            }
            .listRowBackground(Tema.cartao)
        }
        .scrollContentBackground(.hidden)
        .background(Tema.fundo.ignoresSafeArea())
        .navigationTitle("Ajustes")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Desconectar do carro?", isPresented: $confirmarDesconexao, titleVisibility: .visible) {
            Button("Desconectar", role: .destructive, action: desligar)
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("O acesso, o nome e a última leitura serão apagados deste iPhone.\(modelo.abastecimentos.fila.isEmpty ? "" : " Os abastecimentos que falta enviar também.")")
        }
        .onAppear { nome = modelo.nomeDoCarro ?? "" }
        .onChange(of: modelo.nomeDoCarro) { _, novo in nome = novo ?? "" }
        // Sair também guarda: quem mudou o nome não precisa tocar em "OK" no teclado.
        .onDisappear { if modelo.modo == .ligado, nome != modelo.nomeDoCarro ?? "" { modelo.darNome(nome) } }
    }

    private func ligar(_ acao: @escaping @MainActor () async throws -> Void) {
        problema = nil
        Task {
            do {
                try await acao()
            } catch {
                mostrar(mensagemDeLigacao(error))
            }
        }
    }

    private func desligar() {
        Task {
            do {
                try await modelo.desligar()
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

/// Até 4, na ordem em que aparecem no Início.
private struct EditorDeAtalhos: View {
    @AppStorage(Atalho.chave) private var guardados = Atalho.padrao

    private var lista: [Atalho] { Atalho.ler(guardados) }

    var body: some View {
        let lista = lista
        Section {
            ForEach(Array(lista.enumerated()), id: \.element) { i, atalho in
                HStack(spacing: 4) {
                    Label(atalho.descricao, systemImage: atalho.icone)
                    Spacer(minLength: 8)
                    botao("chevron.up", "Subir \(atalho.descricao)", ativo: i > 0) { mudar { $0.swapAt(i, i - 1) } }
                    botao("chevron.down", "Descer \(atalho.descricao)", ativo: i < lista.count - 1) { mudar { $0.swapAt(i, i + 1) } }
                    botao("minus.circle.fill", "Tirar \(atalho.descricao)", ativo: true) { mudar { $0.remove(at: i) } }
                }
            }
            if lista.count < Atalho.maximo {
                ForEach(Atalho.allCases.filter { !lista.contains($0) }) { atalho in
                    Button { mudar { $0.append(atalho) } } label: { Label(atalho.descricao, systemImage: "plus") }
                        .foregroundStyle(Tema.acao)
                        .accessibilityLabel("Adicionar \(atalho.descricao)")
                }
            }
        } header: {
            Text("Atalhos do Início")
        } footer: {
            Text(lista.count < Atalho.maximo ? "Até 4, na ordem em que aparecem." : "Até 4, na ordem em que aparecem. Tire um para escolher outro.")
        }
    }

    private func mudar(_ mudanca: (inout [Atalho]) -> Void) {
        var nova = lista
        mudanca(&nova)
        withAnimation { guardados = Atalho.escrever(nova) }
    }

    private func botao(_ icone: String, _ nome: String, ativo: Bool, _ acao: @escaping () -> Void) -> some View {
        Button(action: acao) { Image(systemName: icone).frame(width: 40, height: 44).contentShape(.rect) }
            .buttonStyle(.borderless)
            .foregroundStyle(ativo ? Tema.secundario : Tema.trilho)
            .disabled(!ativo)
            .accessibilityLabel(nome)
    }
}
