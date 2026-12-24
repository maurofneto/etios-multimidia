import Foundation

final class FerramentaAgenda: Ferramenta {
    let id = "agenda", nome = "Agenda", icone = "calendar"
    let descricao = "Lê o Calendário do iPhone, com as contas que você já usa nele, e prepara eventos para você salvar."
    let pessoal = true
    let ligacao = LigacaoDaFerramenta.conectavel
    private let calendario: any Calendario

    init(calendario: any Calendario) { self.calendario = calendario }

    struct Leitura: Codable, Equatable { var inicio: String, fim: String, maximo: Int? }
    struct Novo: Codable, Equatable { var titulo: String, quando: String? }

    let funcoes = [
        FuncaoDaFerramenta(
            nome: "agenda_ler", descricao: "Lista os compromissos entre dois momentos. Peça só o período de que a pergunta precisa, até 62 dias.",
            parametros: #"{"type":"object","properties":{"inicio":{"type":"string","description":"2026-12-25 ou 2026-12-25T15:00"},"fim":{"type":"string","description":"Fim, sem incluir"},"maximo":{"type":"integer"}},"required":["inicio","fim"]}"#,
            altera: false, fazendo: "Vendo sua agenda"
        ),
        FuncaoDaFerramenta(
            nome: "agenda_criar", descricao: "Prepara um evento para a pessoa conferir e salvar.",
            parametros: #"{"type":"object","properties":{"titulo":{"type":"string"},"quando":{"type":"string","description":"2026-12-25 para o dia inteiro ou 2026-12-25T15:00"}},"required":["titulo"]}"#,
            altera: true, fazendo: "Preparando o evento"
        ),
    ]

    var temAcesso: Bool { calendario.podeEventos }

    func conectar() async throws {
        guard await calendario.pedirEventos() else { throw FalhaDaFerramenta("Libere o acesso total a Calendários em Ajustes > Apps > Bino.") }
    }

    func executar(_ funcao: String, argumentos: Data, agora: Date) async throws -> ResultadoDaFerramenta {
        if funcao == "agenda_criar" {
            let a = try JSONDecoder().decode(Novo.self, from: argumentos)
            let quando = DataDoArgumento.ler(a.quando)
            return .rascunho(.init(tipo: .evento, titulo: a.titulo, quando: quando?.data, temHora: quando?.temHora ?? false))
        }
        let a = try JSONDecoder().decode(Leitura.self, from: argumentos)
        guard let inicio = DataDoArgumento.ler(a.inicio)?.data, let fim = DataDoArgumento.ler(a.fim)?.data, inicio < fim else {
            throw FalhaDaFerramenta("Não entendi o dia.")
        }
        guard fim.timeIntervalSince(inicio) <= 62 * 86_400 else { throw FalhaDaFerramenta("Período longo demais. Peça até 62 dias.") }
        let achados = calendario.eventos(de: inicio, ate: fim)
        guard !achados.isEmpty else { return .texto("Nada na agenda nesse período.") }
        let mostrar = achados.prefix(min(max(a.maximo ?? 10, 1), 20))
        var linhas = mostrar.map { "\(Self.dia($0.inicio, agora: agora))\($0.diaInteiro ? "" : ", \(Self.hora($0.inicio))"): \($0.titulo.prefix(120))" }
        if a.maximo == nil, achados.count > mostrar.count { linhas.append("E mais \(achados.count - mostrar.count).") }
        return .texto(linhas.joined(separator: "\n"))
    }

    /// O próximo com hora marcada, até o fim de amanhã. O local vai sem links, que podem dar acesso a uma reunião.
    func proximo(agora: Date) -> CompromissoDaAgenda? {
        let c = Calendar.current
        guard let fim = c.date(byAdding: .day, value: 2, to: c.startOfDay(for: agora)),
              var achado = calendario.eventos(de: agora, ate: fim).first(where: { !$0.diaInteiro && $0.inicio > agora }) else { return nil }
        let local = AgendaNoCarro.limpar(achado.local ?? "", 120)
        achado.local = local.isEmpty ? nil : local
        return achado
    }

    func salvar(_ r: RascunhoDaFerramenta) async throws { try calendario.criarEvento(r) }

    static func dia(_ d: Date, agora: Date) -> String {
        let c = Calendar.current
        let dias = c.dateComponents([.day], from: c.startOfDay(for: agora), to: c.startOfDay(for: d)).day
        if dias == 0 { return "Hoje" }
        if dias == 1 { return "Amanhã" }
        let semana = d.formatted(Date.FormatStyle(locale: Locale(identifier: "pt_BR")).weekday(.wide))
        return "\(semana.prefix(1).uppercased())\(semana.dropFirst()), \(Textos.dia(d, agora: agora))"
    }

    static func hora(_ d: Date) -> String { d.formatted(Date.FormatStyle(locale: Locale(identifier: "pt_BR")).hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)) }
}
