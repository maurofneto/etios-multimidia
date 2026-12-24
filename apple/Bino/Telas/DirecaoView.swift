import MapKit
import SwiftUI

/// Como cada viagem foi dirigida, em palavras.
struct DirecaoView: View {
    let modelo: ModeloDaDirecao
    let acessoRecusado: Bool
    /// O painel manda só os dados deste perfil.
    var soMeus = false
    var eu: String?
    @Environment(\.dismiss) private var fechar

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) { conteudo }
                    .padding(20)
                    .frame(maxWidth: 640)
                    .frame(maxWidth: .infinity)
            }
            .refreshable { await Task { await modelo.atualizar() }.value }
            .background(Tema.fundo.ignoresSafeArea())
            .foregroundStyle(Tema.texto)
            .navigationTitle("Direção")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fechar") { fechar() } } }
        }
        .tint(Tema.acao)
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
                if !dados.semana.isEmpty {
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
            }
        } else if modelo.erro == nil {
            ProgressView("Consultando o painel").frame(maxWidth: .infinity).padding(.top, 60)
        }
    }
}

private struct SemanaView: View {
    let semana: Direcao.Semana
    let eu: String?

    private var linhas: [String] {
        var l: [String] = []
        let viagens = Int(semana.viagens ?? 0)
        l.append("\(viagens) \(viagens == 1 ? "viagem" : "viagens")\(semana.km.map { ", \(Textos.numero($0, casas: 1)) km" } ?? "")")
        if let f = semana.freadas_100km, let a = semana.arrancadas_100km {
            l.append("A cada 100 km: \(Textos.numero(f, casas: 1)) freadas e \(Textos.numero(a, casas: 1)) arrancadas fortes")
        }
        if let k = semana.kml { l.append("Média de \(Textos.numero(k, casas: 1)) km/l") }
        if let p = semana.parado_ligado_s, p >= 60 { l.append("Parado com o motor ligado por \(Direcao.Viagem.tempo(p))") }
        return l
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let quem = Direcao.Viagem.quem(semana.motorista, menos: eu) { Text(verbatim: quem).fontWeight(.semibold) }
            ForEach(linhas, id: \.self) { Text($0).font(.subheadline).foregroundStyle(Tema.secundario) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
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

    private var eventos: [Direcao.Viagem.Evento] { viagem.eventos ?? [] }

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

private extension Direcao.Viagem {
    var quando: String { "\(Textos.dia(Date(timeIntervalSince1970: inicio))), \(Self.hora(inicio))" }

    static func hora(_ t: Double) -> String {
        Date(timeIntervalSince1970: t).formatted(Date.FormatStyle(locale: Locale(identifier: "pt_BR")).hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
    }
}
