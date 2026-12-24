import Foundation

final class FerramentaListas: Ferramenta {
    let id = "listas", nome = "Listas", icone = "checklist"
    let descricao = "Lê os Lembretes do iPhone e prepara itens para você salvar."
    let pessoal = true
    let ligacao = LigacaoDaFerramenta.conectavel
    private let calendario: any Calendario

    init(calendario: any Calendario) { self.calendario = calendario }

    struct Leitura: Codable, Equatable { var lista: String? }
    struct Novo: Codable, Equatable { var titulo: String, lista: String?, quando: String? }

    let funcoes = [
        FuncaoDaFerramenta(
            nome: "listas_ler", descricao: "Mostra os itens abertos de uma lista. Só leia todas se a pessoa pedir todas.",
            parametros: #"{"type":"object","properties":{"lista":{"type":"string","description":"Nome da lista. Sem ele, todas"}}}"#, altera: false, fazendo: "Vendo suas listas"
        ),
        FuncaoDaFerramenta(
            nome: "listas_criar", descricao: "Prepara um lembrete ou item de lista para a pessoa conferir e salvar.",
            parametros: #"{"type":"object","properties":{"titulo":{"type":"string"},"lista":{"type":"string"},"quando":{"type":"string","description":"2026-12-25 ou 2026-12-25T15:00"}},"required":["titulo"]}"#,
            altera: true, fazendo: "Preparando o item"
        ),
    ]

    var temAcesso: Bool { calendario.podeLembretes }

    func conectar() async throws {
        guard await calendario.pedirLembretes() else { throw FalhaDaFerramenta("Libere o acesso a Lembretes em Ajustes > Apps > Bino.") }
    }

    func executar(_ funcao: String, argumentos: Data, agora: Date) async throws -> ResultadoDaFerramenta {
        if funcao == "listas_criar" {
            let a = try JSONDecoder().decode(Novo.self, from: argumentos)
            let quando = DataDoArgumento.ler(a.quando)
            return .rascunho(.init(
                tipo: .lembrete, titulo: a.titulo, quando: quando?.data, temHora: quando?.temHora ?? false, lista: try a.lista.map(achar)
            ))
        }
        let pedida = try JSONDecoder().decode(Leitura.self, from: argumentos).lista.map(achar)
        let itens = await calendario.itensAbertos().filter { pedida == nil || $0.lista == pedida }
        guard !itens.isEmpty else { return .texto(pedida.map { "A lista \($0) está vazia." } ?? "Nenhum lembrete em aberto.") }
        var linhas = itens.prefix(15).map { i in
            "• \(i.titulo.prefix(120))\(i.quando.map { " (\(FerramentaAgenda.dia($0, agora: agora).lowercased()))" } ?? "")"
        }
        if itens.count > 15 { linhas.append("E mais \(itens.count - 15).") }
        return .texto(linhas.joined(separator: "\n"))
    }

    func salvar(_ r: RascunhoDaFerramenta) async throws { try calendario.criarLembrete(r) }

    /// "compras" acha "Compras" e "Lista de compras".
    private func achar(_ pedida: String) throws -> String {
        let todas = calendario.listas()
        func igual(_ a: String, _ b: String) -> Bool { a.compare(b, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
        if let l = todas.first(where: { igual($0, pedida) }) ?? todas.first(where: { $0.range(of: pedida, options: [.caseInsensitive, .diacriticInsensitive]) != nil }) { return l }
        throw FalhaDaFerramenta("Não achei a lista \"\(pedida)\" em Lembretes.\(todas.isEmpty ? "" : " Você tem: \(todas.prefix(8).joined(separator: ", ")).")")
    }
}
