import Foundation
import Observation

/// Manda os próximos compromissos do iPhone para o painel mostrar. Contrato: "Agenda do iPhone na central".
@MainActor @Observable
final class AgendaNoCarro {
    nonisolated static let explicacao = "Para aparecer no carro, o título, o horário e o local dos compromissos dos próximos 7 dias, de todos os calendários do iPhone, vão ao servidor do carro. Convidados, notas e links não vão. Atualiza quando você abre o Bino."

    struct Evento: Encodable, Equatable {
        var ini: Int, fim: Int, dia_todo: Bool, titulo: String, local: String
    }

    struct Corpo: Encodable, Equatable {
        var ligado: Bool, eventos: [Evento]
    }

    private struct Recebido: Decodable { let ok: Bool }

    /// Só fica ligada com o toque da pessoa: ao conectar a Agenda ou nesta chave.
    private(set) var mostrar: Bool

    @ObservationIgnored private let calendario: any Calendario
    @ObservationIgnored private let preferencias: UserDefaults
    @ObservationIgnored private var envio: EnvioAoPainel?
    @ObservationIgnored private var ultimo: Corpo?
    @ObservationIgnored private var esperarAte = Date.distantPast
    @ObservationIgnored private var geracao = 0
    @ObservationIgnored private var enviando = false
    private static let chave = "agendaNoCarro", chaveDoEnviado = "agendaNoCarroEnviada"

    init(calendario: any Calendario, preferencias: UserDefaults) {
        (self.calendario, self.preferencias) = (calendario, preferencias)
        mostrar = preferencias.bool(forKey: Self.chave)
    }

    /// O painel pode ter uma lista deste iPhone. Fica salvo para apagar depois, se faltar internet na hora.
    private var podeTerNoPainel: Bool {
        get { preferencias.bool(forKey: Self.chaveDoEnviado) }
        set { preferencias.set(newValue, forKey: Self.chaveDoEnviado) }
    }

    func usar(_ endereco: EnderecoDoPainel, configuracao: URLSessionConfiguration) {
        soltar()
        envio = EnvioAoPainel(endereco: endereco, configuracao: configuracao)
    }

    func mudar(_ ligada: Bool) {
        guardar(ligada)
        Task { await sincronizar(forcar: true) }
    }

    /// Outro carro ou outro perfil: a pessoa liga de novo se quiser. Com `apagando`, tenta tirar a lista do painel antigo.
    func esquecer(apagando: Bool) {
        if apagando, podeTerNoPainel, let envio {
            Task {
                _ = try? await envio.enviar(Corpo(ligado: false, eventos: []), para: .agenda, como: Recebido.self)
                envio.encerrar()
            }
            self.envio = nil
        }
        soltar()
        guardar(false)
        podeTerNoPainel = false
    }

    private func soltar() {
        geracao += 1
        envio?.encerrar()
        (envio, ultimo, esperarAte) = (nil, nil, .distantPast)
    }

    private func guardar(_ ligada: Bool) {
        mostrar = ligada
        preferencias.set(ligada, forKey: Self.chave)
    }

    /// Envia se algo mudou. `forcar` repete ao abrir ou voltar ao app, porque o painel descarta a lista depois de 7 dias.
    func sincronizar(forcar: Bool = false, agora: Date = .now) async {
        guard !enviando, forcar || agora >= esperarAte else { return }
        enviando = true
        defer { enviando = false }
        var repetir = forcar
        while let envio, let corpo = desejado(agora), repetir || corpo != ultimo {
            repetir = false
            let minha = geracao
            if corpo.ligado { podeTerNoPainel = true }
            do {
                _ = try await envio.enviar(corpo, para: .agenda, como: Recebido.self)
                guard minha == geracao else { continue }
                ultimo = corpo
                if !corpo.ligado { podeTerNoPainel = false }
            } catch {
                guard minha == geracao else { continue }
                // Painel sem a rota ou fora do ar: nada a mostrar, tenta depois.
                if !corpo.ligado, error as? ErroDoEnvio == .semAcesso { podeTerNoPainel = false }
                esperarAte = agora.addingTimeInterval(300)
                // A chave pode ter mudado durante o envio.
                if desejado(agora)?.ligado == corpo.ligado { return }
            }
        }
    }

    /// Nulo: nada a enviar nem a apagar.
    private func desejado(_ agora: Date) -> Corpo? {
        guard mostrar, calendario.podeEventos else { return podeTerNoPainel ? Corpo(ligado: false, eventos: []) : nil }
        return Corpo(ligado: true, eventos: Self.eventos(calendario.eventos(de: agora, ate: agora.addingTimeInterval(7 * 86_400)), agora: agora))
    }

    static func eventos(_ achados: [CompromissoDaAgenda], agora: Date) -> [Evento] {
        achados.map { c in
            let fim = c.fim ?? c.inicio.addingTimeInterval(c.diaInteiro ? 86_400 : 3600), titulo = limpar(c.titulo, 80)
            return Evento(ini: Int(c.inicio.timeIntervalSince1970), fim: Int(fim.timeIntervalSince1970), dia_todo: c.diaInteiro,
                          titulo: titulo.isEmpty ? "Compromisso" : titulo, local: limpar(c.local ?? "", 120))
        }
        .filter { $0.fim > Int(agora.timeIntervalSince1970) }
        .sorted { $0.ini < $1.ini }
        .prefix(40).map(\.self)
    }

    /// Tira links e emails, que podem dar acesso a uma reunião ou dizer quem foi convidado.
    private static func limpar(_ texto: String, _ limite: Int) -> String {
        var t = texto
        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) {
            for achado in detector.matches(in: t, range: NSRange(t.startIndex..., in: t)).reversed() {
                if let r = Range(achado.range, in: t) { t.removeSubrange(r) }
            }
        }
        t = t.components(separatedBy: .whitespacesAndNewlines.union(.controlCharacters)).filter { !$0.isEmpty }.joined(separator: " ")
        return String(String.UnicodeScalarView(t.unicodeScalars.prefix(limite)))
    }
}
