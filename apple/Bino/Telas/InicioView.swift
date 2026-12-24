import SwiftUI

struct InicioView: View {
    let modelo: ModeloDoInicio
    let conectar: () -> Void
    @Environment(\.scenePhase) private var fase
    @State private var mostrarConexao = false
    @State private var mostrarAbastecimento = false
    @State private var mostrarBino = false
    @State private var mostrarDestino = false
    @State private var mostrarDirecao = false

    var body: some View {
        ScrollView {
            // Redesenha para a idade da leitura andar mesmo sem dado novo.
            TimelineView(.periodic(from: .now, by: 15)) { relogio in
                conteudo(agora: max(relogio.date, .now))
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .refreshable {
            // Tarefa própria: o gesto não cancela a leitura quando a tela redesenha.
            await Task { await modelo.atualizar(completo: true) }.value
        }
        .background(Tema.fundo.ignoresSafeArea())
        .foregroundStyle(Tema.texto)
        .tint(Tema.acao)
        .sheet(isPresented: $mostrarConexao) { ConexaoView(modelo: modelo) }
        .sheet(isPresented: $mostrarAbastecimento) {
            AbastecimentoView(modelo: modelo.abastecimentos, combustivel: modelo.estado?.combustivel, acessoRecusado: modelo.erro == .recusado, soMeus: modelo.soMeus)
        }
        .sheet(isPresented: $mostrarBino) {
            if let conversa = modelo.conversa { BinoView(modelo: modelo, conversa: conversa) }
        }
        .sheet(isPresented: $mostrarDestino) {
            if let destinos = modelo.destinos { EnviarDestinoView(modelo: destinos, acessoRecusado: modelo.erro == .recusado) }
        }
        .sheet(isPresented: $mostrarDirecao) {
            if let direcao = modelo.direcao { DirecaoView(modelo: direcao, acessoRecusado: modelo.erro == .recusado, soMeus: modelo.soMeus, eu: modelo.perfil?.nomeLimpo) }
        }
        .task(id: fase) {
            guard fase == .active else { return }
            var completo = true
            while !Task.isCancelled {
                await modelo.atualizar(completo: completo)
                completo = false
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }

    private func conteudo(agora: Date) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            if modelo.modo == .exemplo {
                AvisoDeExemplo(ligar: conectar)
            } else if let erro = modelo.erro {
                AvisoDeErro(erro: erro, estado: modelo.estado, agora: agora)
            } else if modelo.estado?.incompleto == true {
                Aviso(texto: "Parte dos dados não atualizou agora.", cor: Tema.atencao)
            }

            if let estado = modelo.estado {
                Cabecalho(nome: modelo.nomeDoCarro ?? "Bino", estado: estado, agora: agora, abrirConexao: modelo.modo == .exemplo ? nil : { mostrarConexao = true })
                CarroView(estado: estado)
                Autonomia(estado: estado)
                Atalhos(
                    conectado: modelo.modo != .exemplo,
                    faltaEnviar: modelo.abastecimentos.fila.count,
                    perguntar: { if modelo.conversa == nil { conectar() } else { mostrarBino = true } },
                    enviarDestino: { if modelo.destinos == nil { conectar() } else { mostrarDestino = true } },
                    abastecer: { mostrarAbastecimento = true }
                )
                Informacoes(estado: estado, agora: agora, soMeus: modelo.soMeus, abrirDirecao: modelo.direcao == nil ? nil : { mostrarDirecao = true }) { mostrarAbastecimento = true }
            } else if modelo.erro != nil {
                Button("Tentar de novo") { Task { await modelo.atualizar(completo: true) } }
                    .buttonStyle(.bordered)
                    .foregroundStyle(Tema.acao)
                Button("Conexão com o carro") { mostrarConexao = true }
                    .buttonStyle(.bordered)
                    .foregroundStyle(Tema.acao)
            } else {
                ProgressView("Consultando o carro")
                    .frame(maxWidth: .infinity)
                    .padding(.top, 80)
            }
        }
    }
}

struct Aviso: View {
    let texto: String
    let cor: Color

    var body: some View {
        Label(texto, systemImage: "exclamationmark.triangle.fill")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(cor)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cor.opacity(0.14), in: .rect(cornerRadius: 10))
            .accessibilityElement(children: .combine)
    }
}

private struct AvisoDeExemplo: View {
    let ligar: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Aviso(texto: "Dados de exemplo, não são do seu carro", cor: Tema.atencao)
            Button(action: ligar) {
                Text("Conectar ao carro").foregroundStyle(Tema.acao).frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        }
    }
}

private struct AvisoDeErro: View {
    let erro: ErroDoPainel
    let estado: EstadoDoCarro?
    let agora: Date

    var body: some View {
        Aviso(texto: texto, cor: Tema.perigo)
    }

    private var texto: String {
        guard let leitura = estado?.leituraEm else { return erro.mensagem }
        return "\(erro.mensagem) Mostrando a última leitura, de \(Textos.idade(agora.timeIntervalSince(leitura))) atrás."
    }
}

private struct Cabecalho: View {
    let nome: String
    let estado: EstadoDoCarro
    let agora: Date
    let abrirConexao: (() -> Void)?

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(nome)
                    .font(.largeTitle.bold())
                    .accessibilityAddTraits(.isHeader)
                Text(estado.textoDaSituacao(em: agora))
                    .font(.body)
                    .foregroundStyle(Tema.secundario)
                    .accessibilityLabel(estado.textoDaSituacao(em: agora, falado: true))
            }
            Spacer(minLength: 8)
            if let abrirConexao {
                Button(action: abrirConexao) {
                    Image(systemName: "gearshape")
                        .font(.title3)
                        .foregroundStyle(Tema.acao)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel("Conexão com o carro")
            }
        }
    }
}

private struct Autonomia: View {
    let estado: EstadoDoCarro
    @ScaledMetric(relativeTo: .largeTitle) private var tamanho = 76.0
    @ScaledMetric(relativeTo: .body) private var alturaDaBarra = 12.0

    private var textoDoTanque: String {
        guard let nivel = estado.nivelDoTanque else { return "Tanque: sem dado" }
        return "Tanque \(Int((nivel * 100).rounded()))%" + (estado.tanqueEstimado ? ", estimado" : "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Autonomia")
                    .font(.subheadline)
                    .foregroundStyle(Tema.secundario)
                if let km = estado.autonomiaKm {
                    Text("\(pequeno("uns")) \(Text("\(Textos.kmAproximado(km))").font(.system(size: tamanho, weight: .bold, design: .rounded))) \(pequeno("km"))")
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                        .accessibilityLabel("uns \(Textos.kmAproximado(km)) quilômetros")
                } else {
                    Text(Textos.semDado)
                        .font(.largeTitle.bold())
                        .foregroundStyle(Tema.secundario)
                }
                if let faixa = estado.textoDaFaixa {
                    Text(faixa).font(.subheadline).foregroundStyle(Tema.secundario)
                }
                if estado.autonomiaKm != nil, estado.autonomiaSemConsumoMedido {
                    Text("Estimativa inicial, ainda sem consumo medido")
                        .font(.subheadline)
                        .foregroundStyle(Tema.atencao)
                }
            }
            .accessibilityElement(children: .combine)

            Capsule()
                .fill(Tema.trilho)
                .frame(height: alturaDaBarra)
                .overlay(alignment: .leading) {
                    GeometryReader { espaco in
                        Capsule()
                            .fill(estado.corDoTanque)
                            .frame(width: espaco.size.width * (estado.nivelDoTanque ?? 0))
                    }
                }
                .accessibilityHidden(true)

            Text(textoDoTanque)
                .font(.subheadline.weight(.medium))
        }
    }

    private func pequeno(_ texto: String) -> Text {
        Text(texto).font(.title2.weight(.semibold)).foregroundStyle(Tema.secundario)
    }
}

/// O Bino e o destino dependem do painel: no exemplo, levam à conexão.
private struct Atalhos: View {
    let conectado: Bool
    let faltaEnviar: Int
    let perguntar: () -> Void
    let enviarDestino: () -> Void
    let abastecer: () -> Void
    @Environment(\.dynamicTypeSize) private var tamanhoDoTexto
    @ScaledMetric(relativeTo: .title3) private var alturaDoIcone = 26.0

    var body: some View {
        let emColuna = tamanhoDoTexto >= .xxxLarge
        let disposicao = emColuna
            ? AnyLayout(VStackLayout(spacing: 10))
            : AnyLayout(HStackLayout(spacing: 10))

        disposicao {
            Button(action: perguntar) {
                cartao("Bino", "bubble.left.and.text.bubble.right.fill", conectado ? "Perguntar" : "Conecte antes", emColuna: emColuna)
            }
            Button(action: enviarDestino) {
                cartao("Destino", "location.fill", conectado ? "Enviar" : "Conecte antes", emColuna: emColuna)
            }
            Button(action: abastecer) {
                cartao("Abasteci", "fuelpump.fill", faltaEnviar == 0 ? "Registrar" : "Falta enviar", emColuna: emColuna)
            }
        }
        .buttonStyle(.plain)
    }

    private func cartao(_ nome: String, _ icone: String, _ detalhe: String, emColuna: Bool) -> some View {
        VStack(alignment: emColuna ? .leading : .center, spacing: 6) {
            Image(systemName: icone)
                .font(.title3)
                .foregroundStyle(Tema.acao)
                .frame(height: alturaDoIcone)
            Text(nome).font(.subheadline.weight(.semibold))
            Text(detalhe)
                .font(.caption)
                .foregroundStyle(Tema.secundario)
        }
        .padding(.horizontal, emColuna ? 16 : 6)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: emColuna ? .leading : .center)
        .background(Tema.cartao, in: .rect(cornerRadius: 16))
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(nome), \(detalhe.lowercased())")
    }
}

private struct Informacoes: View {
    let estado: EstadoDoCarro
    let agora: Date
    let soMeus: Bool
    /// Nulo no modo de exemplo, que não tem painel para consultar.
    let abrirDirecao: (() -> Void)?
    let abrirAbastecimento: () -> Void
    @Environment(\.openURL) private var abrir

    private var corDaManutencao: Color {
        switch estado.manutencao?.pior ?? .semDado {
        case .ok: Tema.ok
        case .logo: Tema.atencao
        case .vencido: Tema.perigo
        case .semDado: Tema.secundario
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if case .parado(let posicao) = estado.localizacao {
                Button { abrir(posicao.urlDoMapas) } label: {
                    Linha(titulo: "Localização", detalhe: "Ver no Mapas", icone: "mappin.and.ellipse", corDoDetalhe: Tema.acao)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Abre o Mapas da Apple onde o carro parou")
            } else {
                Linha(titulo: "Localização", detalhe: estado.textoSemPosicao, icone: "mappin.and.ellipse")
            }
            Divider().padding(.leading, 16)
            Linha(titulo: soMeus ? "Suas viagens" : "Viagens", detalhe: estado.textoDeViagens(em: agora), icone: "road.lanes")
            Divider().padding(.leading, 16)
            if let abrirDirecao {
                Button(action: abrirDirecao) {
                    Linha(titulo: "Direção", detalhe: "Ver como foi", icone: "steeringwheel", corDoDetalhe: Tema.acao)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Abre o resumo de cada viagem")
                Divider().padding(.leading, 16)
            }
            Button(action: abrirAbastecimento) {
                Linha(titulo: "Combustível", detalhe: estado.textoDeCombustivel, icone: "fuelpump", corDoDetalhe: Tema.acao)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Abre os abastecimentos")
            Divider().padding(.leading, 16)
            Linha(titulo: "Manutenção", detalhe: estado.manutencao?.texto ?? Textos.semDado, icone: "wrench.and.screwdriver", corDoIcone: corDaManutencao)
        }
        .background(Tema.cartao, in: .rect(cornerRadius: 16))
    }
}

private extension EstadoDoCarro.Posicao {
    /// Esquema do próprio app Mapas: a coordenada não passa por site nenhum.
    var urlDoMapas: URL {
        let ponto = String(format: "%.6f,%.6f", locale: Locale(identifier: "en_US_POSIX"), latitude, longitude)
        return URL(string: "maps://?ll=\(ponto)&q=Carro")!
    }
}

private struct Linha: View {
    let titulo: String
    let detalhe: String
    let icone: String
    var corDoIcone = Tema.secundario
    var corDoDetalhe = Tema.secundario
    @Environment(\.dynamicTypeSize) private var tamanhoDoTexto
    @ScaledMetric(relativeTo: .body) private var larguraDoIcone = 26.0

    var body: some View {
        // Com texto muito grande, o ícone vai para cima e o título usa a largura toda.
        let disposicao = tamanhoDoTexto.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))

        disposicao {
            Image(systemName: icone)
                .foregroundStyle(corDoIcone)
                .frame(width: larguraDoIcone)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    Text(titulo).lineLimit(1)
                    Spacer(minLength: 12)
                    Text(detalhe).lineLimit(1).foregroundStyle(corDoDetalhe)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(titulo)
                    Text(detalhe).foregroundStyle(corDoDetalhe).multilineTextAlignment(.leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .font(.body)
        .padding(16)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(titulo)
        .accessibilityValue(detalhe)
    }
}
