import MapKit
import SwiftUI

/// Escolhe um lugar e manda para a central. Nada vai sem o toque em "Enviar para a central".
struct EnviarDestinoView: View {
    /// O que já vem preenchido quando o Bino abre a tela.
    enum Pedido: Hashable { case busca(String), favorito(Favorito) }

    let modelo: ModeloDeDestinos
    var acessoRecusado = false
    var pedido: Pedido?
    /// O Bino já entendeu se é parada ou troca.
    var modoPedido: ModoDaRota?
    /// A rota que está no carro agora, se este iPhone puder saber.
    var rota: AgoraNoCarro.Rota?
    /// Na aba Mapa: sem Fechar, com o mapa e o andamento no topo.
    var naAba = false
    var carro: EstadoDoCarro.Posicao?
    var comandos: ModeloDeComandos?
    @Environment(\.dismiss) private var fechar
    @Environment(\.scenePhase) private var fase
    @State private var texto = ""
    @State private var escolhido: AlvoDoDestino?
    @State private var preparado = false
    @State private var modo = ModoDaRota.parada
    @State private var confirmar: Comando?
    @State private var camera = MapCameraPosition.automatic
    @FocusState private var digitando: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) { conteudo }
                    .padding(20)
                    .frame(maxWidth: 640)
                    .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Tema.fundo.ignoresSafeArea())
            .foregroundStyle(Tema.texto)
            .navigationTitle(naAba ? "Mapa" : "Enviar destino")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { if !naAba { ToolbarItem(placement: .cancellationAction) { Button("Fechar") { fechar() } } } }
            .confirmarComando($confirmar) { cmd in Task { await comandos?.enviar(cmd) } }
            .safeAreaInset(edge: .bottom) { if let escolhido { rodape(escolhido) } }
        }
        .tint(Tema.acao)
        .task(id: fase) {
            guard fase == .active else { return }
            await modelo.atualizar()
            await preparar()
        }
        .task(id: intervalo) {
            guard let intervalo else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(intervalo))
                if !Task.isCancelled { await modelo.atualizar() }
            }
        }
        .onDisappear { modelo.limparBusca() }
        .onAppear { if let modoPedido { modo = modoPedido } }
        .onChange(of: escolhido) { camera = .automatic }
    }

    /// Mais curto enquanto a central não responde. Mudar o valor recomeça a espera na hora.
    private var intervalo: Int? {
        guard fase == .active else { return nil }
        return modelo.dados?.envio?.emAberto == true ? 5 : 30
    }

    private var lugar: Lugar? { if case .lugar(let l) = escolhido { l } else { nil } }
    private var escolheModo: Bool { rota != nil || modoPedido != nil }

    private func comandosDaRota(_ rota: AgoraNoCarro.Rota) -> [Comando] {
        rota.parada == nil ? [.outras_rotas, .cancelar_rota] : [.outras_rotas, .tirar_parada, .cancelar_rota]
    }

    @ViewBuilder private var topoDoMapa: some View {
        if carro != nil || lugar != nil {
            Map(position: $camera) {
                if let carro { Marker("Carro", systemImage: "car.fill", coordinate: .init(latitude: carro.latitude, longitude: carro.longitude)).tint(Tema.acao) }
                if let lugar { Marker(lugar.nome, coordinate: .init(latitude: lugar.lat, longitude: lugar.lon)).tint(Tema.perigo) }
            }
            .frame(height: 260)
            .clipShape(.rect(cornerRadius: 16))
        }
        if let rota {
            CartaoDoPercurso(rota: rota, agora: .now)
            if let comandos {
                HStack(alignment: .top, spacing: 6) {
                    ForEach(comandosDaRota(rota), id: \.self) { cmd in
                        BotaoDoComando(comando: cmd) { confirmar = cmd }
                    }
                }
                .disabled(comandos.ocupado)
                AndamentoDoComando(modelo: comandos)
            }
        }
    }

    @ViewBuilder private var conteudo: some View {
        if naAba { topoDoMapa }
        if modelo.semRota, !acessoRecusado {
            ContentUnavailableView("Em breve", systemImage: "location", description: Text("O painel do carro ainda não tem esta parte."))
        } else if let erro = modelo.erro {
            Aviso(texto: erro.mensagem, cor: Tema.perigo)
        }
        if let problema = modelo.problema { Aviso(texto: problema, cor: Tema.perigo) }

        if let dados = modelo.dados {
            if let envio = dados.envio { EstadoDoEnvio(envio: envio) }
            if modelo.semPermissao {
                Bloco(titulo: "Para enviar por aqui") {
                    Text("Com o carro parado, abra no painel Ajustes > Conexões > Celulares e ligue \"envia destino\" neste iPhone.")
                        .foregroundStyle(Tema.secundario)
                }
            } else {
                campoDeBusca
                if !dados.favoritos.isEmpty { favoritos(dados.favoritos) }
                if let resultados = modelo.resultados {
                    Bloco(titulo: "Resultados") {
                        if resultados.isEmpty {
                            Text("Não achei esse lugar. Tente o nome da rua ou do bairro.").foregroundStyle(Tema.secundario)
                        }
                        lista(resultados.map(AlvoDoDestino.lugar))
                    }
                }
                if let recentes = dados.recentes?.lugares, !recentes.isEmpty {
                    Bloco(titulo: "Recentes") { lista(recentes.map(AlvoDoDestino.lugar)) }
                }
            }
        } else if modelo.erro == nil {
            ProgressView("Consultando o painel").frame(maxWidth: .infinity).padding(.top, 60)
        }
    }

    /// Salvos na central, a um toque.
    private func favoritos(_ salvos: [Favorito]) -> some View {
        HStack(spacing: 8) {
            ForEach(salvos, id: \.self) { favorito in
                let alvo = AlvoDoDestino.favorito(favorito), marcado = escolhido == alvo
                Button {
                    digitando = false
                    escolhido = alvo
                } label: {
                    Label(alvo.nome, systemImage: favorito == .casa ? "house.fill" : "briefcase.fill")
                        .foregroundStyle(marcado ? .white : Tema.texto)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 44)
                        .background(marcado ? Tema.botao : Tema.cartao, in: .capsule)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(marcado ? .isSelected : [])
            }
        }
    }

    private var campoDeBusca: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(Tema.secundario).accessibilityHidden(true)
            TextField("Rua, lugar ou bairro", text: $texto)
                .focused($digitando)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .onSubmit(buscar)
            if modelo.buscando {
                ProgressView().accessibilityLabel("Buscando")
            } else {
                Button("Buscar", action: buscar)
                    .foregroundStyle(semTexto ? Tema.secundario : Tema.acao)
                    .disabled(semTexto)
            }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 52)
        .background(Tema.cartao, in: .rect(cornerRadius: 16))
    }

    private var semTexto: Bool { texto.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private func lista(_ alvos: [AlvoDoDestino]) -> some View {
        ForEach(alvos, id: \.self) { alvo in
            Button {
                digitando = false
                escolhido = alvo
            } label: {
                LinhaDoAlvo(alvo: alvo, escolhido: alvo == escolhido)
            }
            .buttonStyle(.plain)
            if alvo != alvos.last { Divider() }
        }
    }

    private func rodape(_ alvo: AlvoDoDestino) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(alvo.nome).font(.headline).lineLimit(2)
            if modelo.dados?.envio?.emAberto == true {
                Text("Fica no lugar do destino anterior, que ainda não teve resposta.").font(.footnote).foregroundStyle(Tema.secundario)
            }
            if escolheModo {
                Picker("O que fazer com a rota", selection: $modo) {
                    ForEach(ModoDaRota.allCases, id: \.self) { Text($0.nome).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            BotaoPrincipal(titulo: "Enviar para a central", ocupado: modelo.enviando, textoOcupado: "Enviando") { enviar(alvo) }
                .disabled(modelo.enviando)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Tema.fundo)
    }

    /// Uma vez só: voltar ao app não repete a busca.
    private func preparar() async {
        guard !preparado, modelo.dados?.pode_enviar == true else { return }
        preparado = true
        switch pedido {
        case .busca(let pedida):
            texto = pedida
            await fazerBusca()
        case .favorito(let favorito):
            if modelo.dados?.favoritos.contains(favorito) == true {
                escolhido = .favorito(favorito)
            } else {
                modelo.problema = "\(favorito.nome) não está salvo na central."
            }
        case nil: break
        }
    }

    private func buscar() {
        digitando = false
        Task { await fazerBusca() }
    }

    private func fazerBusca() async {
        escolhido = nil
        await modelo.buscar(texto)
        // Com mais de um resultado, a pessoa escolhe.
        if let unico = modelo.resultados, unico.count == 1 { escolhido = .lugar(unico[0]) }
    }

    private func enviar(_ alvo: AlvoDoDestino) {
        Task {
            let foi = await modelo.enviar(alvo, modo: escolheModo ? modo : nil)
            if foi { escolhido = nil }
            let aviso = foi ? modelo.dados?.envio?.textoDoEstado : modelo.problema
            if let aviso { AccessibilityNotification.Announcement(aviso).post() }
        }
    }
}

private struct LinhaDoAlvo: View {
    let alvo: AlvoDoDestino
    let escolhido: Bool

    private var icone: String {
        switch alvo {
        case .favorito(.casa): "house.fill"
        case .favorito(.trab): "briefcase.fill"
        case .lugar: "mappin.circle"
        }
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: icone).foregroundStyle(Tema.acao)
            VStack(alignment: .leading, spacing: 2) {
                Text(alvo.nome)
                if case .lugar(let lugar) = alvo, let info = lugar.info {
                    Text(info).font(.subheadline).foregroundStyle(Tema.secundario)
                }
            }
            Spacer(minLength: 8)
            if escolhido { Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Tema.acao) }
        }
        .frame(minHeight: 32)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(escolhido ? .isSelected : [])
    }
}

private struct EstadoDoEnvio: View {
    let envio: EnvioDeDestino

    /// Nulo quando o envio acabou sem chegar.
    private var passo: Int? {
        switch envio.situacao {
        case .aguardando: 1
        case .mostrado, .aceito: 2
        case nil: 0
        case .recusado, .vencido: nil
        }
    }

    private var aparencia: (icone: String, cor: Color) {
        switch envio.situacao {
        case .aceito: ("checkmark.circle.fill", Tema.ok)
        case .recusado: ("xmark.circle.fill", Tema.perigo)
        case .vencido: ("clock.badge.xmark", Tema.atencao)
        case .aguardando, .mostrado, nil: ("clock", Tema.acao)
        }
    }

    var body: some View {
        Bloco(titulo: "Último envio") {
            if let passo {
                HStack(alignment: .top, spacing: 8) {
                    ForEach(Array(["Enviado", "Na fila", "No carro"].enumerated()), id: \.offset) { i, nome in
                        VStack(alignment: .leading, spacing: 6) {
                            Capsule().fill(i <= passo ? Tema.acao : Tema.trilho).frame(height: 4)
                            Text(nome).font(.footnote).foregroundStyle(i <= passo ? Tema.texto : Tema.secundario)
                        }
                    }
                }
                .accessibilityHidden(true)
            }
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(systemName: aparencia.icone).foregroundStyle(aparencia.cor)
                VStack(alignment: .leading, spacing: 2) {
                    if let nome = envio.nome { Text(nome).fontWeight(.semibold) }
                    Text(envio.textoDoEstado).font(.subheadline).foregroundStyle(Tema.secundario)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }
}
