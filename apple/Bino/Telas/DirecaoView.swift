import MapKit
import SwiftUI

/// Como cada viagem foi dirigida, em palavras.
struct DirecaoView: View {
    let modelo: ModeloDaDirecao
    let acessoRecusado: Bool
    /// O painel manda só os dados deste perfil.
    var soMeus = false
    var eu: String?

    var body: some View {
        Pagina(espaco: 20) { conteudo }
            .refreshable { await Task { await modelo.atualizar() }.value }
            .navigationTitle("Direção")
            .navigationBarTitleDisplayMode(.inline)
            .task { await modelo.atualizar() }
    }

    @ViewBuilder private var conteudo: some View {
        if modelo.semRota, !acessoRecusado {
            ContentUnavailableView("Em breve", systemImage: "steeringwheel", description: Text("O painel do carro ainda não tem esta parte."))
        } else if let erro = modelo.erro {
            Aviso(texto: erro.mensagem, cor: Tema.perigo)
        }
        if let dados = modelo.dados {
            if dados.viagens.isEmpty {
                ContentUnavailableView("Nenhuma viagem ainda", systemImage: "steeringwheel", description: Text("As próximas viagens aparecem aqui."))
            } else {
                // Com uma pessoa só, viagens e km sobem para o cartão grande.
                let unica = dados.semana.count == 1 ? dados.semana.first : nil
                StatusDaDirecao(geral: dados.geral(em: .now), soMeus: soMeus, viagens: unica?.textoDasViagens)
                if let unica {
                    if unica.temDetalhe {
                        Bloco(titulo: unica.freadas_100km != nil && unica.arrancadas_100km != nil ? "A cada 100 km" : "Consumo") { SemanaView(semana: unica, eu: eu, sozinha: true) }
                    }
                } else if !dados.semana.isEmpty {
                    Bloco(titulo: soMeus ? "Sua semana" : "Esta semana") {
                        ForEach(Array(dados.semana.enumerated()), id: \.offset) { SemanaView(semana: $0.element, eu: eu) }
                    }
                }
                Bloco(titulo: soMeus ? "Suas viagens" : "Viagens") {
                    ForEach(dados.viagens) { v in
                        NavigationLink { ViagemView(viagem: v, eu: eu) } label: { ViagemLinha(viagem: v, eu: eu) }.buttonStyle(.plain)
                        if v.id != dados.viagens.last?.id { Divider() }
                    }
                }
                if soMeus { Text("O painel mostra a este iPhone só as suas viagens.").font(.footnote).foregroundStyle(Tema.secundario) }
            }
        } else if modelo.erro == nil {
            ProgressView("Consultando o painel").frame(maxWidth: .infinity).padding(.top, 60)
        }
    }
}

private struct StatusDaDirecao: View {
    let geral: ResumoDaDirecao?
    let soMeus: Bool
    let viagens: String?
    @ScaledMetric(relativeTo: .largeTitle) private var tamanho = 46.0

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(geral?.antigo == true ? "Últimas viagens" : soMeus ? "Sua semana" : "Esta semana").foregroundStyle(Tema.secundario)
            Text(geral.map { "Direção \($0.palavra.lowercased())" } ?? "Sem medida")
                .font(.system(size: tamanho, weight: .bold))
                .tracking(-1)
                .foregroundStyle(geral == nil ? Tema.secundario : geral?.palavra == "Suave" ? Tema.ok : Tema.atencao)
                .minimumScaleFactor(0.5)
            if let viagens { Text(viagens) }
            Text(geral?.frase ?? "Freadas e arrancadas ainda não foram medidas").font(viagens == nil ? .body : .subheadline).foregroundStyle(viagens == nil ? Tema.texto : Tema.secundario)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Tema.cartao, in: .rect(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }
}

private extension Direcao.Semana {
    var textoDasViagens: String {
        let n = Int(viagens ?? 0)
        return "\(n) \(n == 1 ? "viagem" : "viagens")\(km.map { ", \(Textos.numero($0, casas: 1)) km" } ?? "")"
    }

    var temDetalhe: Bool { kml != nil || (parado_ligado_s ?? 0) >= 60 || (freadas_100km != nil && arrancadas_100km != nil) }
}

private struct SemanaView: View {
    let semana: Direcao.Semana
    let eu: String?
    var sozinha = false

    private var linhas: [String] {
        var l = sozinha ? [] : [semana.textoDasViagens]
        if let k = semana.kml { l.append("Média de \(Textos.numero(k, casas: 1)) km/l") }
        if let p = semana.parado_ligado_s, p >= 60 { l.append("Parado com o motor ligado por \(Direcao.Viagem.tempo(p))") }
        return l
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let quem = Direcao.Viagem.quem(semana.motorista, menos: eu) { Text(verbatim: quem).fontWeight(.semibold) }
            if !sozinha { textos }
            if let f = semana.freadas_100km, let a = semana.arrancadas_100km {
                if !sozinha { Text("A cada 100 km").font(.subheadline.weight(.semibold)).padding(.top, 8) }
                barra("Freadas fortes", f, de: max(f, a, 10))
                barra("Arrancadas fortes", a, de: max(f, a, 10)).padding(.bottom, sozinha ? 8 : 0)
            }
            if sozinha { textos }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private extension SemanaView {
    var textos: some View {
        ForEach(linhas, id: \.self) { Text($0).font(.subheadline).foregroundStyle(Tema.secundario) }
    }

    func barra(_ nome: String, _ valor: Double, de maior: Double) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            LabeledContent(nome, value: Textos.numero(valor, casas: 1)).font(.subheadline)
            Barrinha(parte: valor / maior, cor: valor < 2 ? Tema.ok : Tema.atencao)
        }
    }
}

private struct ViagemLinha: View {
    let viagem: Direcao.Viagem
    let eu: String?

    private var distanciaEQuem: String {
        [viagem.km.map { "\(Textos.numero($0, casas: 1)) km" }, Direcao.Viagem.quem(viagem.motorista, menos: eu)].compactMap(\.self).joined(separator: ", ")
    }

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(viagem.quando).fontWeight(.semibold)
                Text(viagem.resumo).font(.subheadline)
                if !distanciaEQuem.isEmpty { Text(verbatim: distanciaEQuem).font(.subheadline).foregroundStyle(Tema.secundario) }
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right").foregroundStyle(Tema.secundario).accessibilityHidden(true)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

private struct ViagemView: View {
    let viagem: Direcao.Viagem
    let eu: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Bloco(titulo: viagem.quando) {
                    Text(viagem.resumo).font(.headline)
                    ForEach(viagem.detalhes, id: \.self) { Text($0) }
                    if let quem = Direcao.Viagem.quem(viagem.motorista, menos: eu) { Text(verbatim: quem).foregroundStyle(Tema.secundario) }
                }
                Bloco(titulo: "Números") {
                    numero("Distância", viagem.km, "km", casas: 1)
                    LabeledContent("Duração", value: Direcao.Viagem.tempo(max(0, viagem.fim - viagem.inicio)))
                    numero("Velocidade média", viagem.vmedia, "km/h")
                    numero("Velocidade máxima", viagem.vmax, "km/h")
                    numero("Consumo", viagem.kml, "km/l", casas: 1)
                }
                MapaDosEventos(viagem: viagem)
            }
            .padding(20)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(Tema.fundo.ignoresSafeArea())
        .foregroundStyle(Tema.texto)
        .navigationTitle("Viagem")
    }

    private func numero(_ nome: String, _ valor: Double?, _ unidade: String, casas: Int = 0) -> some View {
        LabeledContent(nome, value: valor.map { "\(Textos.numero($0, casas: casas)) \(unidade)" } ?? Textos.semDado)
    }
}

/// Onde foram as freadas e arrancadas. Precisa da permissão de localização.
struct MapaDosEventos: View {
    let viagem: Direcao.Viagem

    private var eventos: [Direcao.Viagem.Evento] { viagem.eventos ?? [] }

    var body: some View {
        if let area = viagem.area {
            Map(initialPosition: .region(MKCoordinateRegion(
                center: .init(latitude: area.lat, longitude: area.lon), span: .init(latitudeDelta: area.altura, longitudeDelta: area.largura)
            ))) {
                ForEach(Array(eventos.enumerated()), id: \.offset) { _, e in
                    if let p = e.ponto {
                        Marker("\(e.nome), \(Direcao.Viagem.hora(e.t))", systemImage: "exclamationmark", coordinate: .init(latitude: p.lat, longitude: p.lon))
                            .tint(e.qual == .freada ? Tema.perigo : Tema.atencao)
                    }
                }
            }
            .frame(height: 280)
            .clipShape(.rect(cornerRadius: 16))
        } else if !eventos.isEmpty {
            Text("Para ver os pontos no mapa, com o carro parado, abra no painel Ajustes > Conexões > Celulares e ligue \"vê onde estacionou\" neste iPhone.")
                .font(.footnote)
                .foregroundStyle(Tema.secundario)
        }
    }
}

extension Direcao.Viagem {
    var quando: String { "\(Textos.dia(Date(timeIntervalSince1970: inicio))), \(Self.hora(inicio))" }

    static func hora(_ t: Double) -> String {
        Textos.hora(Date(timeIntervalSince1970: t))
    }
}
