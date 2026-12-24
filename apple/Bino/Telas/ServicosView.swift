import SwiftUI

struct ServicoLinha: View {
    let servico: FerramentaServico

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label { Text(verbatim: servico.nome) } icon: { Image(systemName: servico.icone) }.font(.headline)
            Text(verbatim: "\(servico.guardado.site), \(servico.guardado.ligadas.count) \(servico.guardado.ligadas.count == 1 ? "função ligada" : "funções ligadas")")
                .font(.subheadline).foregroundStyle(Tema.secundario)
            if !servico.guardado.avisos.isEmpty { Text("Uma função mudou e foi desligada.").font(.subheadline).foregroundStyle(Tema.perigo) }
        }
    }
}

struct AdicionarServicoView: View {
    let cadastro: CadastroDeFerramentas
    @Environment(\.dismiss) private var fechar
    @State private var nome = ""
    @State private var endereco = ""
    @State private var chave = ""
    @State private var conectando = false
    @State private var problema: String?
    @State private var novo: FerramentaServico?

    private var pronto: Bool { !conectando && !nome.isEmpty && !endereco.isEmpty }

    var body: some View {
        NavigationStack {
            if let novo {
                ServicoView(servico: novo, cadastro: cadastro).toolbar { ToolbarItem(placement: .confirmationAction) { Button("Pronto") { fechar() } } }
            } else {
                formulario
            }
        }
    }

    private var formulario: some View {
        Form {
            Section {
                TextField("Nome", text: $nome)
                TextField("Endereço, com https://", text: $endereco).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                SecureField("Chave, se o serviço pedir", text: $chave).privacySensitive()
            } footer: {
                Text("Use o endereço MCP que o serviço informa. O endereço e a chave ficam só neste iPhone, protegidos pelo sistema. Serviços que exigem login próprio (OAuth) ainda não funcionam.")
            }
            Section {
                Text("O serviço é de terceiros. A pergunta e os dados que a IA escolher vão para ele, e a resposta passa pelo servidor do carro e vai para a Anthropic. Antes de cada chamada, você vê o que vai sair e decide. Adicione só serviços em que você confia.")
                    .font(.subheadline)
                if let problema { Text(verbatim: problema).foregroundStyle(Tema.perigo) }
                Button("Aceitar e conectar", action: conectar).foregroundStyle(pronto ? Tema.acao : Tema.secundario).disabled(!pronto)
                if conectando { ProgressView("Conectando") }
            }
        }
        .navigationTitle("Adicionar ferramenta")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { fechar() } } }
        .interactiveDismissDisabled(conectando)
    }

    private func conectar() {
        (conectando, problema) = (true, nil)
        Task {
            do {
                novo = try await cadastro.adicionar(nome: nome, endereco: endereco, chave: chave)
                chave = ""
            } catch { problema = (error as? FalhaDaFerramenta)?.mensagem ?? "Não consegui conectar agora." }
            conectando = false
        }
    }
}

struct ServicoView: View {
    let servico: FerramentaServico
    let cadastro: CadastroDeFerramentas
    @Environment(\.dismiss) private var fechar
    @State private var problema: String?
    @State private var apagando = false

    var body: some View {
        Form {
            if !servico.guardado.avisos.isEmpty {
                Section {
                    ForEach(Array(servico.guardado.avisos.enumerated()), id: \.offset) { Text(verbatim: $0.element).foregroundStyle(Tema.perigo) }
                    Button("Entendi") { servico.limparAvisos() }.foregroundStyle(Tema.acao)
                }
            }
            Section {
                Toggle("A IA pode usar", isOn: Binding { cadastro.aceites[servico.id] == true } set: { cadastro.responderAceite($0, para: servico) })
            } footer: {
                Text(verbatim: "Serviço em \(servico.guardado.site). Sem a IA, o Bino não usa este serviço.")
            }
            Section {
                if let problema { Text(verbatim: problema).foregroundStyle(Tema.perigo) }
                ForEach(servico.disponiveis ?? servico.guardado.ligadas) { FuncaoLinha(funcao: $0, servico: servico, cadastro: cadastro, problema: $problema) }
            } header: {
                Text("Funções")
            } footer: {
                Text("Nomes e descrições são do serviço, e o Bino não confere se são verdade. \(cadastro.vagas == 1 ? "Cabe mais 1 função." : "Cabem mais \(cadastro.vagas) funções.")\(servico.recusadas > 0 ? " Outras \(servico.recusadas) não funcionam no Bino." : "")")
            }
            Section { Button("Desligar e apagar", role: .destructive) { apagando = true } }
        }
        .navigationTitle(Text(verbatim: servico.nome))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard cadastro.ligada(servico) else { return }
            do { try await servico.atualizar() } catch is CancellationError {} catch { problema = (error as? FalhaDaFerramenta)?.mensagem ?? "Não consegui consultar o serviço." }
        }
        .confirmationDialog("Desligar \(servico.nome)?", isPresented: $apagando, titleVisibility: .visible) {
            Button("Desligar e apagar", role: .destructive) {
                cadastro.desligar(servico)
                fechar()
            }
        } message: {
            Text("O endereço, a chave e as escolhas saem deste iPhone.")
        }
    }
}

private struct FuncaoLinha: View {
    let funcao: FuncaoDoServico
    let servico: FerramentaServico
    let cadastro: CadastroDeFerramentas
    @Binding var problema: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: Binding { servico.ligada(funcao) } set: { problema = cadastro.mudar(funcao, em: servico, ligada: $0) }) { Text(verbatim: funcao.titulo).font(.headline) }
            if funcao.titulo != funcao.nome { Text(verbatim: funcao.nome).font(.footnote).foregroundStyle(Tema.secundario) }
            if !funcao.descricao.isEmpty { Text(verbatim: funcao.descricao).font(.subheadline).foregroundStyle(Tema.secundario) }
            if !funcao.campos.isEmpty { Text(verbatim: "Recebe: \(funcao.campos.joined(separator: ", "))").font(.footnote).foregroundStyle(Tema.secundario) }
            Text(funcao.soLeitura ? "O serviço diz que é só leitura." : "Pode alterar dados no serviço.").font(.footnote).foregroundStyle(Tema.secundario)
            if servico.ligada(funcao), servico.semPerguntar(funcao) {
                Button("Voltar a perguntar antes") { servico.perguntarSempre(true, em: funcao) }.buttonStyle(.bordered).foregroundStyle(Tema.acao)
            }
        }
        .padding(.vertical, 2)
    }
}

/// O que vai sair, para quem e por qual função. Sem o toque, nada sai.
struct CartaoDoServico: View {
    let pedido: PedidoDeServico
    let responder: (RespostaDoCartao) -> Void
    @State private var semPerguntar = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: "Enviar para \(pedido.servico)?").font(.headline)
            Text(verbatim: "\(pedido.funcao.titulo), em \(pedido.site)").font(.subheadline).foregroundStyle(Tema.secundario)
            if pedido.dados.isEmpty {
                Text("Sem outros dados.")
            } else {
                ForEach(pedido.dados, id: \.nome) { d in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: d.nome).font(.footnote).foregroundStyle(Tema.secundario)
                        Text(verbatim: d.valor)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            if !pedido.funcao.soLeitura { Text("Esta função pode alterar dados no serviço.").font(.footnote).foregroundStyle(Tema.secundario) }
            if pedido.podeLembrar { Toggle("Não perguntar mais nesta função", isOn: $semPerguntar) }
            Button { responder(.enviar(semPerguntar: semPerguntar)) } label: { Text("Enviar").foregroundStyle(.white) }.buttonStyle(.borderedProminent).tint(Tema.botao)
            Button("Não enviar") { responder(.nao) }.buttonStyle(.bordered).foregroundStyle(Tema.acao)
        }
        .onAppear { AccessibilityNotification.Announcement("O Bino precisa da sua confirmação para enviar dados a \(pedido.servico).").post() }
    }
}
