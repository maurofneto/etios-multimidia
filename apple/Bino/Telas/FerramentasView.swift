import SwiftUI

/// O que o Bino pode usar. Fica no app, e não na central.
struct FerramentasView: View {
    let cadastro: CadastroDeFerramentas

    var body: some View {
        Form {
            Section {
                ForEach(cadastro.ferramentas, id: \.id) { FerramentaLinha(ferramenta: $0, cadastro: cadastro) }
            } footer: {
                Text("O Bino só cria eventos e lembretes depois do seu toque em Salvar, e nunca apaga nada. Para retirar uma permissão do iPhone, abra Ajustes > Apps > Bino.")
            }
        }
        .navigationTitle("Ferramentas")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct FerramentaLinha: View {
    let ferramenta: any Ferramenta
    let cadastro: CadastroDeFerramentas
    @State private var conectando = false
    @State private var problema: String?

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
            if let problema { Text(problema).font(.subheadline).foregroundStyle(Tema.perigo) }
            if ferramenta.ligacao == .conectavel {
                Button(ligada ? "Desligar" : "Conectar") {
                    problema = nil
                    if ligada { return cadastro.desligar(ferramenta) }
                    conectando = true
                    Task {
                        problema = await cadastro.conectar(ferramenta)
                        conectando = false
                    }
                }
                .buttonStyle(.bordered)
                .foregroundStyle(Tema.acao)
                .disabled(conectando)
                .accessibilityLabel("\(ligada ? "Desligar" : "Conectar") \(ferramenta.nome)")
            }
        }
        .padding(.vertical, 4)
    }
}

private struct CidadeDoClima: View {
    @Bindable var clima: FerramentaClima

    var body: some View {
        TextField("Cidade, ou vazio para a sua região", text: $clima.cidade).textFieldStyle(.roundedBorder).submitLabel(.done)
    }
}
