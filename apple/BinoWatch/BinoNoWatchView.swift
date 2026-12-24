import SwiftUI
import WatchConnectivity

/// Pergunta pelo iPhone. O Watch não conhece o servidor.
@MainActor @Observable
final class PerguntaPeloIPhone {
    private(set) var pergunta = ""
    private(set) var resposta: RespostaAoWatch?
    private(set) var esperando = false
    /// O que aconteceu com cada opção que a pessoa enviou.
    private(set) var envios: [String: RespostaAoWatch] = [:]
    private(set) var enviando: String?

    func perguntar(_ texto: String) async {
        let limpo = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !limpo.isEmpty, !esperando else { return }
        (pergunta, resposta, envios, esperando) = (limpo, nil, [:], true)
        resposta = await Self.pedir(.perguntar(limpo))
        esperando = false
    }

    func enviar(_ opcao: RespostaAoWatch.Opcao) async {
        guard enviando == nil else { return }
        enviando = opcao.id
        envios[opcao.id] = await Self.pedir(.enviar(id: opcao.id))
        enviando = nil
    }

    /// Fora do MainActor: o sistema responde em outra fila.
    private nonisolated static func pedir(_ pedido: PedidoDoWatch) async -> RespostaAoWatch {
        guard WCSession.default.activationState == .activated, WCSession.default.isReachable else {
            return .falha("O iPhone não está por perto. Aproxime o iPhone e tente de novo.")
        }
        return await withCheckedContinuation { c in
            WCSession.default.sendMessage(pedido.mensagem) { m in
                c.resume(returning: RespostaAoWatch(mensagem: m) ?? .falha("Atualize o Bino no iPhone."))
            } errorHandler: { _ in
                c.resume(returning: .falha("O iPhone não respondeu. Tente de novo."))
            }
        }
    }
}

struct BinoNoWatchView: View {
    @State private var modelo = PerguntaPeloIPhone()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if !modelo.pergunta.isEmpty { Text(verbatim: modelo.pergunta).font(.footnote).foregroundStyle(Tema.secundario) }
                if modelo.esperando { Text("Pensando").foregroundStyle(Tema.secundario) }
                if let r = modelo.resposta {
                    Text(verbatim: r.texto).font(r.texto.count <= 120 ? .title3.weight(.medium) : .body).foregroundStyle(r.falhou ? Tema.perigo : Tema.texto)
                    if r.podeErrar { Text("O Bino pode errar.").font(.footnote).foregroundStyle(Tema.secundario) }
                    if r.opcoes.count == 1 {
                        OpcaoView(opcao: r.opcoes[0], modelo: modelo)
                    } else {
                        ForEach(r.opcoes) { opcao in
                            NavigationLink { ScrollView { OpcaoView(opcao: opcao, modelo: modelo) } } label: { NomeDaOpcao(opcao: opcao) }
                        }
                    }
                }
                LinhaDoBino(estado: modelo.esperando ? .pensando : .parado).frame(height: 20)
                TextFieldLink(prompt: Text("Pergunte ao Bino")) {
                    Label("Perguntar", systemImage: "mic.fill").frame(maxWidth: .infinity)
                } onSubmit: { texto in Task { await modelo.perguntar(texto) } }
                    .tint(Tema.botao)
                    .buttonStyle(.borderedProminent)
                    .disabled(modelo.esperando)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
        }
        .navigationTitle("Bino")
    }
}

private struct NomeDaOpcao: View {
    let opcao: RespostaAoWatch.Opcao

    var body: some View {
        VStack(alignment: .leading) {
            Text(verbatim: opcao.nome).fontWeight(.semibold)
            if let info = opcao.info { Text(verbatim: info).font(.footnote).foregroundStyle(Tema.secundario) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct OpcaoView: View {
    let opcao: RespostaAoWatch.Opcao
    let modelo: PerguntaPeloIPhone

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            NomeDaOpcao(opcao: opcao)
            if let envio = modelo.envios[opcao.id] { Text(verbatim: envio.texto).foregroundStyle(envio.falhou ? Tema.perigo : Tema.ok) }
            if modelo.enviando == opcao.id {
                ProgressView()
            } else if modelo.envios[opcao.id]?.falhou != false {
                Button("Enviar para a central") { Task { await modelo.enviar(opcao) } }.buttonStyle(.borderedProminent).tint(Tema.botao).disabled(modelo.enviando != nil)
            }
        }
    }
}
