import SwiftUI

/// Gasto do mês, o que falta resolver e a lista de abastecimentos.
struct AbastecimentoView: View {
    let modelo: ModeloDeAbastecimentos
    let estado: EstadoDoCarro?
    var acessoRecusado = false
    /// O gasto é só deste perfil. O tanque continua sendo do carro.
    var soMeus = false
    @Environment(\.scenePhase) private var fase
    @State private var formulario: Formulario?

    private struct Formulario: Identifiable {
        let id = UUID()
        var rascunho: RascunhoDeAbastecimento
        /// Guardado que este formulário corrige. Sai da fila quando o novo entra.
        var substitui: String?
    }

    private var combustivelPadrao: EstadoDoCarro.Combustivel? { modelo.combustivelRecente ?? estado?.combustivel }

    var body: some View {
        Pagina { conteudo }
            .refreshable { await Task { await modelo.atualizar() }.value }
            .navigationTitle("Tanque")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) {
                if modelo.podeRegistrar {
                    BotaoPrincipal(titulo: "Registrar abastecimento") {
                        formulario = .init(rascunho: .init(combustivel: combustivelPadrao))
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
                    .padding(.bottom, 24)  // O botão do Bino sobe acima da barra.
                    .frame(maxWidth: .infinity)
                    .background(Tema.fundo)
                }
            }
            .sheet(item: $formulario) { f in
                RegistrarAbastecimentoView(modelo: modelo, rascunho: f.rascunho, substitui: f.substitui)
            }
            .task(id: fase) { if fase == .active { await modelo.atualizar() } }
    }

    @ViewBuilder private var conteudo: some View {
        if let estado { NoTanque(estado: estado) }
        if modelo.exemplo {
            Aviso(texto: "Dados de exemplo, não são do seu carro", cor: Tema.atencao)
        } else if modelo.semRota, !acessoRecusado {
            ContentUnavailableView("Em breve", systemImage: "fuelpump", description: Text("O painel do carro ainda não tem esta parte."))
        } else if let erro = modelo.erro {
            Aviso(texto: erro.mensagem + (modelo.dados == nil ? "" : " Mostrando a última lista."), cor: Tema.perigo)
        }

        if !modelo.fila.isEmpty {
            Bloco(titulo: "Falta enviar") {
                ForEach(modelo.fila) { guardado in
                    LinhaGuardada(
                        guardado: guardado,
                        esperando: modelo.esperando(),
                        corrigir: { formulario = .init(rascunho: .init(corrigindo: guardado.pedido), substitui: guardado.id) },
                        tentar: { Task { await modelo.tentarDeNovo(guardado.id) } },
                        apagar: { modelo.apagarGuardado(guardado.id) }
                    )
                    if guardado.id != modelo.fila.last?.id { Divider() }
                }
            }
        }

        if let dados = modelo.dados {
            if modelo.semPermissao {
                Bloco(titulo: "Para registrar por aqui") {
                    Text("No painel do carro, abra Ajustes > Conexões > Celulares e libere este iPhone. Depois, puxe esta tela para baixo.")
                        .foregroundStyle(Tema.secundario)
                }
            }
            if !modelo.faltaInformar.isEmpty {
                Bloco(titulo: "Falta informar") {
                    ForEach(modelo.faltaInformar) { item in
                        LinhaDetectada(item: item, informar: modelo.podeRegistrar ? {
                            formulario = .init(rascunho: .init(completando: item, combustivel: combustivelPadrao))
                        } : nil)
                        if item.id != modelo.faltaInformar.last?.id { Divider() }
                    }
                }
            }
            GastoDoMes(mes: dados.mes(de: .now), soMeu: soMeus)
            if !dados.meses.isEmpty { GastoPorMes(meses: dados.meses, soMeu: soMeus) }
            Bloco(titulo: "Abastecimentos") {
                if modelo.informados.isEmpty {
                    Text("Nenhum abastecimento registrado.").foregroundStyle(Tema.secundario)
                }
                ForEach(modelo.informados) { item in
                    LinhaDoAbastecimento(item: item, ultimo: item.id == modelo.informados.first?.id)
                    if item.id != modelo.informados.last?.id { Divider() }
                }
            }
        } else if modelo.erro == nil {
            ProgressView("Consultando o painel").frame(maxWidth: .infinity).padding(.top, 60)
        }
    }
}

private struct NoTanque: View {
    let estado: EstadoDoCarro

    private var litros: String {
        let nivel = estado.litrosNoTanque.flatMap { l in estado.capacidadeDoTanque.map { "\(Textos.numero(l, casas: 1)) de \(Textos.numero($0)) litros" } }
        let media = estado.kmPorLitro.map { "média de \(Textos.numero($0, casas: 1)) km/l" }
        return [nivel, media, estado.combustivel?.rawValue.lowercased()].compactMap(\.self).joined(separator: ", ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            CarroView(estado: estado)
            TanqueGrande(estado: estado)
            if !litros.isEmpty { Text(litros).foregroundStyle(Tema.secundario) }
        }
    }
}

struct Bloco<Conteudo: View>: View {
    let titulo: String
    @ViewBuilder let conteudo: Conteudo

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(titulo).font(.headline).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 14) { conteudo }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Tema.cartao, in: .rect(cornerRadius: 16))
        }
    }
}

private struct GastoDoMes: View {
    let mes: Abastecimentos.Mes?
    let soMeu: Bool

    var body: some View {
        Bloco(titulo: soMeu ? "Seu gasto neste mês" : "Neste mês") {
            if let mes {
                VStack(alignment: .leading, spacing: 4) {
                    Text(mes.gasto.map(Textos.reais) ?? Textos.semDado)
                        .font(.largeTitle.bold())
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                    Text(mes.custo_km.map { "\(Textos.reais($0)) por km" } ?? "Custo por km: sem dado")
                        .foregroundStyle(Tema.secundario)
                }
                .accessibilityElement(children: .combine)
                if mes.incompleto == true {
                    Label("Valor parcial: há abastecimento sem litros ou preço.", systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Tema.atencao)
                }
            } else {
                Text("Nenhum abastecimento neste mês.").foregroundStyle(Tema.secundario)
            }
        }
    }
}

/// Barras de pé. Com texto muito grande, deitadas, para o valor caber.
private struct GastoPorMes: View {
    let meses: [Abastecimentos.Mes]
    let soMeu: Bool
    @Environment(\.dynamicTypeSize) private var tamanhoDoTexto

    private var recentes: [Abastecimentos.Mes] { Array(meses.sorted { $0.mes > $1.mes }.prefix(6)) }

    var body: some View {
        let maior = recentes.compactMap(\.gasto).max() ?? 0
        Bloco(titulo: soMeu ? "Seu gasto por mês" : "Gasto por mês") {
            if tamanhoDoTexto.isAccessibilitySize { deitadas(maior) } else { dePe(maior) }
        }
    }

    private func dePe(_ maior: Double) -> some View {
        HStack(alignment: .bottom, spacing: 10) {
            ForEach(recentes.reversed()) { mes in
                let atual = mes.id == recentes.first?.id
                VStack(spacing: 6) {
                    Text(mes.gasto.map { Textos.numero($0) + (mes.incompleto == true ? "*" : "") } ?? "–").font(.caption2).foregroundStyle(atual ? Tema.texto : Tema.secundario)
                    RoundedRectangle(cornerRadius: 6)
                        .fill(atual ? Tema.acao : Tema.trilho)
                        .frame(height: maior > 0 ? max(4, 110 * max(0, mes.gasto ?? 0) / maior) : 4)
                    Text(Textos.mes(mes.mes).prefix(3).lowercased()).font(.caption).foregroundStyle(atual ? Tema.texto : Tema.secundario)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(Textos.mes(mes.mes)), \(mes.gasto.map(Textos.reais) ?? Textos.semDado)\(mes.incompleto == true ? ", parcial" : "")")
            }
        }
        .overlay(alignment: .bottomLeading) {
            if recentes.contains(where: { $0.incompleto == true }) {
                Text("* Valor parcial").font(.caption).foregroundStyle(Tema.secundario).offset(y: 22).accessibilityHidden(true)
            }
        }
        .padding(.bottom, recentes.contains { $0.incompleto == true } ? 22 : 0)
    }

    private func deitadas(_ maior: Double) -> some View {
        Group {
            ForEach(recentes) { mes in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(Textos.mes(mes.mes))
                        Spacer(minLength: 12)
                        Text((mes.gasto.map(Textos.reais) ?? Textos.semDado) + (mes.incompleto == true ? ", parcial" : ""))
                            .foregroundStyle(Tema.secundario)
                            .multilineTextAlignment(.trailing)
                    }
                    .font(.subheadline)
                    Capsule().fill(Tema.trilho).frame(height: 10).overlay(alignment: .leading) {
                        GeometryReader { espaco in
                            Capsule().fill(Tema.acao).frame(width: maior > 0 ? espaco.size.width * max(0, mes.gasto ?? 0) / maior : 0)
                        }
                    }
                    .accessibilityHidden(true)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

private struct LinhaDoAbastecimento: View {
    let item: Abastecimentos.Item
    let ultimo: Bool

    private var detalhe: String {
        [item.litros.map { "\(Textos.numero($0, casas: 2)) litros" }, item.combustivel.flatMap(EstadoDoCarro.Combustivel.init(chave:))?.rawValue,
         item.preco_litro.map { "\(Textos.reais($0)) por litro" }, item.cheio == true ? "tanque cheio" : nil, item.posto]
            .compactMap { $0 }.joined(separator: ", ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if ultimo { Text("Último").font(.footnote.weight(.semibold)).foregroundStyle(Tema.acao) }
            HStack(alignment: .firstTextBaseline) {
                Text(Textos.dia(item.quando))
                Spacer(minLength: 12)
                Text(item.total.map(Textos.reais) ?? Textos.semDado).fontWeight(.semibold)
            }
            Text(detalhe).font(.subheadline).foregroundStyle(Tema.secundario)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct LinhaDetectada: View {
    let item: Abastecimentos.Item
    let informar: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(Textos.dia(item.quando))
                Text(item.litros.map { "Cerca de \(Textos.numero($0, casas: 1)) litros, pelo nível do tanque" } ?? "O nível do tanque subiu")
                    .font(.subheadline)
                    .foregroundStyle(Tema.secundario)
            }
            .accessibilityElement(children: .combine)
            if let informar {
                Button("Informar litros e preço", action: informar).buttonStyle(.bordered).foregroundStyle(Tema.acao)
            }
        }
    }
}

private struct LinhaGuardada: View {
    let guardado: AbastecimentoGuardado
    let esperando: Bool
    let corrigir: () -> Void
    let tentar: () -> Void
    let apagar: () -> Void
    @State private var confirmar = false

    var body: some View {
        let p = guardado.pedido
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(Textos.dia(Date(timeIntervalSince1970: TimeInterval(p.t))))
                    Spacer(minLength: 12)
                    Text(Textos.reais(p.total)).fontWeight(.semibold)
                }
                Text(guardado.recusa?.mensagem ?? (esperando
                    ? "Muitos registros seguidos, tente mais tarde. Está guardado neste iPhone."
                    : "Guardado neste iPhone. Vai sozinho quando o painel responder."))
                    .font(.subheadline)
                    .foregroundStyle(guardado.recusa == nil ? Tema.secundario : Tema.perigo)
            }
            .accessibilityElement(children: .combine)
            if let recusa = guardado.recusa {
                ViewThatFits(in: .horizontal) {
                    HStack { botoes(recusa) }
                    VStack(alignment: .leading) { botoes(recusa) }
                }
                .buttonStyle(.bordered)
                .confirmationDialog("Apagar este abastecimento?", isPresented: $confirmar, titleVisibility: .visible) {
                    Button("Apagar", role: .destructive, action: apagar)
                    Button("Cancelar", role: .cancel) {}
                } message: {
                    Text("Ele ainda não chegou ao painel.")
                }
            }
        }
    }

    @ViewBuilder private func botoes(_ recusa: RecusaDoRegistro) -> some View {
        if case .semPermissao = recusa {
            Button("Tentar de novo", action: tentar).foregroundStyle(Tema.acao)
        } else {
            Button("Corrigir", action: corrigir).foregroundStyle(Tema.acao)
        }
        Button("Apagar") { confirmar = true }.foregroundStyle(Tema.perigo)
    }
}

/// Litros, preço e combustível. O total aparece antes de salvar.
struct RegistrarAbastecimentoView: View {
    let modelo: ModeloDeAbastecimentos
    @State var rascunho: RascunhoDeAbastecimento
    var substitui: String?
    @Environment(\.dismiss) private var fechar
    @State private var problema: String?
    @State private var salvando = false
    @FocusState private var campo: Campo?

    private enum Campo { case litros, preco, posto }

    var body: some View {
        NavigationStack {
            Form {
                if let problema {
                    Section { Label(problema, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Tema.perigo) }
                }
                Section {
                    numero("Litros", exemplo: "30,5", texto: $rascunho.litros, campo: .litros)
                    numero("Preço por litro", exemplo: "4,19", texto: $rascunho.preco, campo: .preco)
                    HStack(alignment: .firstTextBaseline) {
                        Text("Total")
                        Spacer()
                        Text(rascunho.total.map(Textos.reais) ?? "–").font(.title2.bold())
                    }
                    .accessibilityElement(children: .combine)
                } footer: {
                    if rascunho.completa != nil { Text("Os litros são uma estimativa pelo nível do tanque. Confira no cupom.") }
                }
                Section {
                    Picker("Combustível", selection: $rascunho.combustivel) {
                        Text("Etanol").tag(EstadoDoCarro.Combustivel?.some(.etanol))
                        Text("Gasolina").tag(EstadoDoCarro.Combustivel?.some(.gasolina))
                    }
                    .pickerStyle(.segmented)
                    Toggle("Tanque cheio", isOn: $rascunho.cheio)
                    TextField("Posto (opcional)", text: $rascunho.posto).focused($campo, equals: .posto).submitLabel(.done)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollContentBackground(.hidden)
            .background(Tema.fundo.ignoresSafeArea())
            .navigationTitle(rascunho.completa == nil ? "Registrar" : "Informar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { fechar() }.disabled(salvando) }
                ToolbarItem(placement: .confirmationAction) {
                    if salvando {
                        ProgressView().accessibilityLabel("Salvando")
                    } else {
                        Button("Salvar", action: salvar).disabled(rascunho.total == nil)
                    }
                }
            }
        }
        .tint(Tema.acao)
        .interactiveDismissDisabled(salvando)
        .onAppear { campo = rascunho.litros.isEmpty ? .litros : .preco }
    }

    private func numero(_ nome: String, exemplo: String, texto: Binding<String>, campo qual: Campo) -> some View {
        LabeledContent(nome) {
            TextField(exemplo, text: texto)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .focused($campo, equals: qual)
                .accessibilityLabel(nome)
        }
    }

    private func salvar() {
        guard !salvando else { return }
        problema = nil
        let pedido: PedidoDeAbastecimento
        do { pedido = try rascunho.pedido() } catch { return mostrar(error.mensagem) }
        campo = nil
        salvando = true
        Task {
            defer { salvando = false }
            do throws(ModeloDeAbastecimentos.Falha) {
                _ = try await modelo.registrar(pedido)
                if let substitui { modelo.apagarGuardado(substitui) }
                fechar()
            } catch {
                mostrar(error.mensagem)
            }
        }
    }

    private func mostrar(_ mensagem: String) {
        problema = mensagem
        AccessibilityNotification.Announcement(mensagem).post()
    }
}
