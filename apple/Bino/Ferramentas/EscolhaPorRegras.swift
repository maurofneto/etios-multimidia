import Foundation

/// Regras simples em português. Na dúvida, devolve nulo e a pergunta segue para o servidor.
struct EscolhaPorRegras: EscolheFerramenta {
    func escolher(_ pergunta: String, entre funcoes: [FuncaoDaFerramenta], agora: Date) async -> ChamadaDeFerramenta? {
        let frase = pergunta.trimmingCharacters(in: CharacterSet(charactersIn: " .,!?\n"))
            .replacingOccurrences(of: #"(?i)^(ei |oi )?bino,? +"#, with: "", options: .regularExpression)
        guard let c = criar(frase, agora) ?? ler(frase, agora), funcoes.contains(where: { $0.nome == c.funcao }) else { return nil }
        return c
    }

    private func criar(_ frase: String, _ agora: Date) -> ChamadaDeFerramenta? {
        let por = "(?:adicion[ae]r?|coloc[ae]r?|coloque|p[õo]e|ponha|inclu[iae]r?|anot[ae]r?|bot[ae]r?)"
        if let g = trechos("^\(por) (.+?) n[ao] (?:minha |meu )?(?:agenda|calend[áa]rio)(.*)$", em: frase)?.grupos {
            return evento("\(g[1] ?? "") \(g[2] ?? "")", agora)
        }
        if let g = trechos("^\(por) (.+?) n[ao]s? (?:minhas? )?listas?(?: d[eoa]s? (.+))?$", em: frase)?.grupos {
            return lembrete(g[1] ?? "", lista: g[2], agora)
        }
        if let g = trechos(#"^(?:me )?lembr[ae]r?(?:-me| me)? (?:de |que |para |pra )?(.+)$"#, em: frase)?.grupos
            ?? trechos(#"^(?:cri[ae]r?|nov[oa]) (?:um |uma )?(?:lembrete|tarefa) (?:de |para |pra )?(.+)$"#, em: frase)?.grupos {
            return lembrete(g[1] ?? "", lista: nil, agora)
        }
        if let g = trechos(#"^(?:marc(?:a|ar)|marque|agend(?:e|ar)|cri[ae]r? (?:um |uma )?(?:evento|compromisso)) (.+)$"#, em: frase)?.grupos {
            return evento(g[1] ?? "", agora)
        }
        // "Agenda dentista amanhã" pede um evento; "agenda de amanhã" pergunta.
        if let g = trechos(#"^agenda (?!d[eoa]s?\b|n[ao]\b|hoje|amanh|depois|dia\b|segunda|ter[çc]a|quarta|quinta|sexta|s[áa]bado|domingo)(.+)$"#, em: frase)?.grupos,
           QuandoNaFrase(g[1] ?? "", agora: agora).data != nil {
            return evento(g[1] ?? "", agora)
        }
        return nil
    }

    private func ler(_ frase: String, _ agora: Date) -> ChamadaDeFerramenta? {
        func tem(_ p: String) -> Bool { trechos(p, em: frase) != nil }
        // A localização do carro nunca vai para a IA.
        if tem(#"\bonde (eu )?(estacionei|parei|deixei o carro)\b|\bonde (est[áa]|ficou|parou|t[áa]) (o |meu |o meu )?carro\b|\bcad[êe] (o |meu |o meu )?carro\b|\bver no mapas?\b"#) {
            return .init("carro_onde", [String: String]())
        }
        if tem(#"\be-?mails?\b|\bcaixa de entrada\b"#) { return email(frase, agora) }
        // Ir até um compromisso é destino, e isso é com o servidor.
        if tem(#"\b(me lev[ae]|rota|ir para|ir pro|caminho|como chego)\b"#) { return nil }
        if tem(#"\b(clima|previs[ãa]o do tempo|chover|chove|chuva|vai fazer (frio|calor|sol))\b|\bo tempo (hoje|amanh[ãa]|em|l[áa])\b|como (est[áa]|vai estar|fica) o tempo\b"#)
            || (tem(#"\btemperatura\b"#) && !tem(#"\b(motor|carro|[áa]gua|[óo]leo|arrefecimento|c[âa]mbio)\b"#)) {
            let semDia = QuandoNaFrase(frase, agora: agora).resto
            let cidade = trechos(#"\bem ([\p{L}][\p{L}' -]{2,60})$"#, em: semDia)?.grupos[1]
            return .init("clima_ver", FerramentaClima.Pedido(cidade: cidade, dia: tem(#"\bamanh[ãa]\b"#) ? "amanha" : "hoje"))
        }
        if tem(#"\b(agenda|compromissos?)\b|\bo que (eu )?tenho (para |pra )?(hoje|amanh|na|n[eo]st|segunda|ter|quarta|quinta|sexta|s[áa]bado|domingo|dia)"#) {
            let c = Calendar.current, hoje = c.startOfDay(for: agora)
            func dias(_ n: Int, de d: Date) -> Date { c.date(byAdding: .day, value: n, to: d)! }
            let (inicio, temHora, fim, maximo): (Date, Bool, Date, Int?) =
                if tem(#"\bpr[óo]ximo compromisso\b"#) { (agora, true, dias(60, de: hoje), 1) }
                else if tem(#"\bsemana\b"#) { (hoje, false, dias(7, de: hoje), nil) }
                else if let d = QuandoNaFrase(frase, agora: agora).data { (c.startOfDay(for: d), false, dias(1, de: c.startOfDay(for: d)), nil) }
                else { (hoje, false, dias(1, de: hoje), nil) }
            return .init("agenda_ler", FerramentaAgenda.Leitura(
                inicio: DataDoArgumento.texto(inicio, temHora: temHora), fim: DataDoArgumento.texto(fim, temHora: false), maximo: maximo
            ))
        }
        if let g = trechos(#"\blista d[eoa]s? ([\p{L}\d][\p{L}\d ]{1,40})$"#, em: frase)?.grupos { return .init("listas_ler", FerramentaListas.Leitura(lista: g[1])) }
        if tem(#"\b(lembretes?|tarefas|minhas? listas?)\b|\bna lista\b"#) { return .init("listas_ler", FerramentaListas.Leitura()) }
        return nil
    }

    /// Aqui só lista ou abre a tela de escrever. Ler o texto de um email é com a IA.
    private func email(_ frase: String, _ agora: Date) -> ChamadaDeFerramenta {
        func tem(_ p: String) -> Bool { trechos(p, em: frase) != nil }
        if tem(#"\b(escrev|mand[ae]|envi[ae]|respond)[a-z]*\b.*\be-?mail"#) {
            let para = trechos(#"([^\s@]+@[^\s@]+\.[^\s@]+)"#, em: frase)?.grupos[1]
            return .init("email_escrever", FerramentaEmail.Escrita(para: para))
        }
        let naoLidos = tem(#"\bn[ãa]o lid|\bnov[oa]s?\b"#) ? true : nil
        if tem(#"\bhoje\b"#) { return .init("email_buscar", FerramentaEmail.Busca(desde: DataDoArgumento.texto(agora, temHora: false), nao_lidos: naoLidos, sem_id: true)) }
        if let quem = trechos(#"\be-?mails? d[aeo] (?!hoje|ontem|semana|m[êe]s|entrada)([\p{L}\d@._-][\p{L}\d@._ -]{1,60})$"#, em: frase)?.grupos[1] {
            return .init("email_buscar", FerramentaEmail.Busca(remetente: quem, nao_lidos: naoLidos, sem_id: true))
        }
        return .init("email_listar", FerramentaEmail.Listagem(nao_lidos: naoLidos, sem_id: true))
    }

    private func evento(_ texto: String, _ agora: Date) -> ChamadaDeFerramenta? {
        let q = QuandoNaFrase(texto, agora: agora)
        return titulo(q.resto).map { .init("agenda_criar", FerramentaAgenda.Novo(titulo: $0, quando: q.data.map { DataDoArgumento.texto($0, temHora: q.temHora) })) }
    }

    private func lembrete(_ texto: String, lista: String?, _ agora: Date) -> ChamadaDeFerramenta? {
        let q = QuandoNaFrase(texto, agora: agora)
        return titulo(q.resto).map {
            .init("listas_criar", FerramentaListas.Novo(titulo: $0, lista: lista, quando: q.data.map { DataDoArgumento.texto($0, temHora: q.temHora) }))
        }
    }

    private func titulo(_ texto: String) -> String? {
        let t = texto.replacingOccurrences(of: #"(?i)^(um|uma|de|que) "#, with: "", options: .regularExpression)
        return t.isEmpty ? nil : String((t.prefix(1).uppercased() + t.dropFirst()).prefix(120))
    }
}
