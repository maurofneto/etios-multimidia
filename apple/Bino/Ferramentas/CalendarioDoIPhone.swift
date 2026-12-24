import EventKit
import Foundation

struct CompromissoDaAgenda: Equatable, Sendable {
    var titulo: String
    var inicio: Date
    var diaInteiro: Bool
    var fim: Date?
    var local: String?
    /// Só quando o local foi escolhido no mapa.
    var ponto: EstadoDoCarro.Posicao?
}

struct ItemDaLista: Equatable, Sendable {
    var titulo: String
    var lista: String
    var quando: Date?
}

/// Calendário e Lembretes do iPhone. Lê e cria; não existe função para apagar nem mudar.
@MainActor
protocol Calendario: AnyObject {
    var podeEventos: Bool { get }
    var podeLembretes: Bool { get }
    func pedirEventos() async -> Bool
    func pedirLembretes() async -> Bool
    func eventos(de: Date, ate: Date) -> [CompromissoDaAgenda]
    func criarEvento(_ r: RascunhoDaFerramenta) throws
    func listas() -> [String]
    func itensAbertos() async -> [ItemDaLista]
    func criarLembrete(_ r: RascunhoDaFerramenta) throws
}

final class CalendarioDoIPhone: Calendario {
    private nonisolated(unsafe) let loja = EKEventStore()

    var podeEventos: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }
    var podeLembretes: Bool { EKEventStore.authorizationStatus(for: .reminder) == .fullAccess }

    nonisolated func pedirEventos() async -> Bool { (try? await loja.requestFullAccessToEvents()) ?? false }
    nonisolated func pedirLembretes() async -> Bool { (try? await loja.requestFullAccessToReminders()) ?? false }

    func eventos(de: Date, ate: Date) -> [CompromissoDaAgenda] {
        loja.events(matching: loja.predicateForEvents(withStart: de, end: ate, calendars: nil))
            .map { CompromissoDaAgenda(titulo: $0.title ?? "Sem título", inicio: $0.startDate, diaInteiro: $0.isAllDay, fim: $0.endDate, local: $0.location,
                                       ponto: $0.structuredLocation?.geoLocation.map { .init(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude) }) }
            .sorted { $0.inicio < $1.inicio }
    }

    func criarEvento(_ r: RascunhoDaFerramenta) throws {
        guard let quando = r.quando, let calendario = loja.defaultCalendarForNewEvents else { throw FalhaDaFerramenta("Escolha um dia e confira se o iPhone tem um calendário padrão.") }
        let e = EKEvent(eventStore: loja)
        e.title = r.titulo
        e.calendar = calendario
        e.isAllDay = !r.temHora
        e.startDate = quando
        e.endDate = r.temHora ? quando.addingTimeInterval(3600) : quando
        try loja.save(e, span: .thisEvent)
    }

    func listas() -> [String] { loja.calendars(for: .reminder).map(\.title) }

    nonisolated func itensAbertos() async -> [ItemDaLista] {
        let busca = loja.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        return await withCheckedContinuation { c in
            loja.fetchReminders(matching: busca) { achados in
                c.resume(returning: (achados ?? []).map {
                    ItemDaLista(titulo: $0.title ?? "Sem título", lista: $0.calendar?.title ?? "", quando: $0.dueDateComponents.flatMap { Calendar.current.date(from: $0) })
                })
            }
        }
    }

    func criarLembrete(_ r: RascunhoDaFerramenta) throws {
        let destino = r.lista.flatMap { nome in loja.calendars(for: .reminder).first { $0.title == nome } } ?? loja.defaultCalendarForNewReminders()
        guard let destino else { throw FalhaDaFerramenta("O iPhone não tem uma lista padrão em Lembretes.") }
        let l = EKReminder(eventStore: loja)
        l.title = r.titulo
        l.calendar = destino
        if let quando = r.quando {
            l.dueDateComponents = Calendar.current.dateComponents(r.temHora ? [.year, .month, .day, .hour, .minute] : [.year, .month, .day], from: quando)
            if r.temHora { l.addAlarm(EKAlarm(absoluteDate: quando)) }
        }
        try loja.save(l, commit: true)
    }
}
