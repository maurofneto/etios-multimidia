import SwiftUI

enum TextosDaIA {
    static let doEmail = " Códigos de acesso e links de senha são ocultados antes, mas algum pode escapar."

    static func explicar(_ f: any Ferramenta) -> String { f is FerramentaEmail ? explicacao + doEmail : explicacao }

    static let explicacao = "O Bino usa a IA Claude, da Anthropic. Quando a pergunta precisar, o trecho lido passa pelo servidor do carro e vai para a Anthropic. Sem permitir, o Bino responde só com regras simples, no iPhone."
}

/// O que o Bino pode usar. Fica no app, e não na central.
struct FerramentasView: View {
    let cadastro: CadastroDeFerramentas
    @State private var adicionando = false

    var body: some View {
        Form {
            Section {
                ForEach(cadastro.ferramentas.filter { !($0 is FerramentaServico) }, id: \.id) { FerramentaLinha(ferramenta: $0, cadastro: cadastro) }
            } footer: {
                Text("Com a IA ligada, a pergunta e o que a ferramenta usada devolver vão para a Anthropic, pelo servidor do carro. A localização do iPhone e a do carro nunca vão. O Bino só cria eventos e lembretes depois do seu toque em Salvar, nunca envia email sozinho e nunca apaga nada. Para retirar uma permissão do iPhone, abra Ajustes > Apps > Bino.")
            }
            if cadastro.podeAdicionar {
                Section {
                    ForEach(cadastro.servicos, id: \.id) { s in
                        NavigationLink { ServicoView(servico: s, cadastro: cadastro) } label: { ServicoLinha(servico: s) }
                    }
                    Button("Adicionar ferramenta") { adicionando = true }.foregroundStyle(Tema.acao)
                } header: {
                    Text("Adicionadas por você")
                } footer: {
                    Text("Para serviços que oferecem um endereço MCP. Antes de cada chamada, o Bino mostra o que vai sair.")
                }
            }
        }
        .sheet(isPresented: $adicionando) { AdicionarServicoView(cadastro: cadastro) }
        .navigationTitle("Ferramentas")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct FerramentaLinha: View {
    let ferramenta: any Ferramenta
    let cadastro: CadastroDeFerramentas
    @State private var conectando = false
    @State private var problema: String?
    @State private var perguntando = false

    private var ligada: Bool { cadastro.ligada(ferramenta) }

    private var estado: String {
        switch ferramenta.ligacao {
        case .sempre: "Sempre ligada"
        case .emBreve: "Em breve"
        case .conectavel: ligada ? "Conectada" : "Desligada"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Label(ferramenta.nome, systemImage: ferramenta.icone).font(.headline)
                Spacer()
                Text(estado).font(.subheadline).foregroundStyle(ligada ? Tema.ok : Tema.secundario)
            }
            .accessibilityElement(children: .combine)
            Text(ferramenta.descricao).font(.subheadline).foregroundStyle(Tema.secundario)
            if let clima = ferramenta as? FerramentaClima, !ligada { CidadeDoClima(clima: clima) }
            if let email = ferramenta as? FerramentaEmail {
                if ligada { if let e = email.endereco { Text(verbatim: e).font(.subheadline) } } else { ContaDoEmail(email: email) }
            }
            if let problema { Text(problema).font(.subheadline).foregroundStyle(Tema.perigo) }
            if ferramenta.ligacao == .conectavel {
                Button(ligada ? "Desligar" : "Conectar") {
                    problema = nil
                    if ligada { return cadastro.desligar(ferramenta) }
                    if ferramenta.pessoal { perguntando = true } else { conectar() }
                }
                .buttonStyle(.bordered)
                .foregroundStyle(Tema.acao)
                .disabled(conectando)
                .accessibilityLabel("\(ligada ? "Desligar" : "Conectar") \(ferramenta.nome)")
                if conectando { ProgressView() }
            }
            if ferramenta.pessoal, ligada {
                Toggle("A IA pode usar", isOn: Binding { cadastro.aceites[ferramenta.id] == true } set: { cadastro.responderAceite($0, para: ferramenta) })
                    .accessibilityLabel("A IA pode usar \(ferramenta.nome)")
                Text(TextosDaIA.explicar(ferramenta)).font(.footnote).foregroundStyle(Tema.secundario)
            }
        }
        .padding(.vertical, 4)
        .alert("Conectar \(ferramenta.nome)", isPresented: $perguntando) {
            Button("Conectar e permitir à IA") { conectar(ia: true) }
            Button("Conectar sem a IA") { conectar(ia: false) }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text(TextosDaIA.explicar(ferramenta))
        }
    }

    private func conectar(ia: Bool? = nil) {
        conectando = true
        Task {
            problema = await cadastro.conectar(ferramenta)
            if problema == nil, let ia { cadastro.responderAceite(ia, para: ferramenta) }
            conectando = false
        }
    }
}

/// Email e senha de app. A senha normal da conta não serve.
private struct ContaDoEmail: View {
    @Bindable var email: FerramentaEmail

    var body: some View {
        Picker("Provedor", selection: $email.provedor) { ForEach(email.provedores) { Text($0.nome).tag($0.id) } }.pickerStyle(.segmented)
        if let p = email.provedores.first(where: { $0.id == email.provedor }) {
            Text("\(p.passos) A senha normal da conta não funciona aqui.").font(.footnote).foregroundStyle(Tema.secundario)
            Link("Criar senha de app", destination: p.criarSenha).buttonStyle(.borderless).font(.subheadline).foregroundStyle(Tema.acao)
            Link("Ajuda do \(p.nome)", destination: p.ajuda).buttonStyle(.borderless).font(.subheadline).foregroundStyle(Tema.acao)
        }
        TextField("Seu email", text: $email.email)
            .textContentType(.emailAddress).keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled().textFieldStyle(.roundedBorder)
        SecureField("Senha de app", text: $email.senha).textFieldStyle(.roundedBorder).privacySensitive()
        Text("O email e a senha de app ficam só neste iPhone, protegidos pelo sistema. O Bino usa os dois só para falar com o provedor.").font(.footnote).foregroundStyle(Tema.secundario)
    }
}

private struct CidadeDoClima: View {
    @Bindable var clima: FerramentaClima

    var body: some View {
        TextField("Cidade, ou vazio para a sua região", text: $clima.cidade).textFieldStyle(.roundedBorder).submitLabel(.done)
    }
}
