import Foundation

/// Grupos do primeiro trecho que casa, sem diferenciar maiúsculas. O grupo 0 é o trecho inteiro.
func trechos(_ padrao: String, em texto: String) -> (grupos: [String?], faixa: Range<String.Index>)? {
    guard let r = try? NSRegularExpression(pattern: padrao, options: .caseInsensitive),
          let m = r.firstMatch(in: texto, range: NSRange(texto.startIndex..., in: texto)), let faixa = Range(m.range, in: texto)
    else { return nil }
    return ((0..<m.numberOfRanges).map { Range(m.range(at: $0), in: texto).map { String(texto[$0]) } }, faixa)
}

/// "dentista amanhã às 15h" vira a data e "dentista".
struct QuandoNaFrase: Equatable {
    var data: Date?
    var temHora = false
    var resto: String

    init(_ frase: String, agora: Date, calendario c: Calendar = .current) {
        resto = frase
        let hoje = c.startOfDay(for: agora)
        var dia: Date?
        var hora: (h: Int, m: Int)?

        func tirar(_ padrao: String, _ s: inout String) -> [String?]? {
            guard let t = trechos(padrao, em: s) else { return nil }
            s.replaceSubrange(t.faixa, with: " ")
            return t.grupos
        }
        func numero(_ g: [String?], _ i: Int) -> Int? { g.indices.contains(i) ? g[i].flatMap { Int($0) } : nil }

        let periodo = "(?: da (manh[ãa]|tarde|noite))?"
        if tirar(#"\b(?:ao )?meio[- ]dia\b"#, &resto) != nil {
            hora = (12, 0)
        } else if let g = tirar(#"(?:\b[àa]s )?\b(\d{1,2})(?: horas?|h|:)(\d{2})?"# + periodo + #"\b"#, &resto)
            ?? tirar(#"\b[àa]s (\d{1,2})(?: e (\d{2}|meia))?"# + periodo + #"\b"#, &resto), let h = numero(g, 1) {
            let tarde = g[3].map { $0.lowercased() == "tarde" || $0.lowercased() == "noite" } ?? false
            let valor = tarde && h < 12 ? h + 12 : h
            let minuto = g[2]?.lowercased() == "meia" ? 30 : numero(g, 2) ?? 0
            if valor < 24, minuto < 60 { hora = (valor, minuto) }
        }

        let semana = ["dom", "seg", "ter", "qua", "qui", "sex", "s"]
        if tirar(#"\bdepois de amanh[ãa]\b"#, &resto) != nil {
            dia = c.date(byAdding: .day, value: 2, to: hoje)
        } else if tirar(#"\b(?:de |para |pra )?amanh[ãa]\b"#, &resto) != nil {
            dia = c.date(byAdding: .day, value: 1, to: hoje)
        } else if tirar(#"\b(?:de |para |pra )?hoje\b"#, &resto) != nil {
            dia = hoje
        } else if let g = tirar(#"\b(?:n[ao] |d[ao] |nest[ae] |para )?(?:pr[óo]xim[ao] )?(domingo|segunda|ter[çc]a|quarta|quinta|sexta|s[áa]bado)(?:-feira| feira)?\b"#, &resto),
                  let nome = g[1]?.lowercased(), let i = semana.firstIndex(where: nome.hasPrefix) {
            dia = c.nextDate(after: hoje, matching: DateComponents(weekday: i + 1), matchingPolicy: .nextTime)
        } else if let g = tirar(#"\b(?:n?o )?(?:dia )?(\d{1,2})/(\d{1,2})\b"#, &resto) ?? tirar(#"\b(?:n?o )?dia (\d{1,2})(?: de (janeiro|fevereiro|mar[çc]o|abril|maio|junho|julho|agosto|setembro|outubro|novembro|dezembro))?\b"#, &resto),
                  let d = numero(g, 1) {
            let meses = ["jan", "fev", "mar", "abr", "mai", "jun", "jul", "ago", "set", "out", "nov", "dez"]
            let mes = numero(g, 2) ?? g[2].flatMap { n in meses.firstIndex { n.lowercased().hasPrefix($0) } }.map { $0 + 1 }
            // "31/02" não existe: fica sem data, e a pessoa escolhe no cartão.
            let base = c.date(byAdding: .second, value: -1, to: hoje)!
            dia = c.nextDate(after: base, matching: DateComponents(month: mes, day: d), matchingPolicy: .strict)
        }

        if let hora {
            let base = dia ?? hoje
            data = c.date(bySettingHour: hora.h, minute: hora.m, second: 0, of: base)
            if dia == nil, let d = data, d <= agora { data = c.date(byAdding: .day, value: 1, to: d) }
            temHora = data != nil
        } else {
            data = dia
        }
        resto = resto.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " ,.;:!?"))
            .replacingOccurrences(of: #"(?i)[ ,]+(em|na|no|para|pra|de)$"#, with: "", options: .regularExpression)
    }
}
