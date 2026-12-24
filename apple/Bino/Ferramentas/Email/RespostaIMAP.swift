import Foundation

/// Um valor em uma resposta IMAP.
enum No: Equatable, Sendable {
    enum Pedaco { case linha(String), literal(Data) }

    case palavra(String), dados(Data), lista([No])

    /// Listas mais fundas que isto são ignoradas: um email malfeito não derruba o app.
    private static let fundo = 40

    var palavra: String? {
        switch self {
        case .palavra(let t): t
        case .dados(let d): TextoDoEmail.utf8OuLatin1(d)
        case .lista: nil
        }
    }

    var dados: Data? {
        switch self {
        case .palavra(let t): t == "NIL" ? nil : Data(t.utf8)
        case .dados(let d): d
        case .lista: nil
        }
    }

    var filhos: [No] { if case .lista(let l) = self { l } else { [] } }

    static func ler(_ pedacos: [Pedaco]) -> [No] {
        var pilha: [[No]] = [[]]
        var excesso = 0
        func guardar(_ n: No) { if excesso == 0 { pilha[pilha.count - 1].append(n) } }
        for p in pedacos {
            guard case .linha(let linha) = p else {
                if case .literal(let d) = p { guardar(.dados(d)) }
                continue
            }
            let u = Array(linha.unicodeScalars)
            var i = 0
            while i < u.count {
                switch u[i] {
                case " ": i += 1
                case "(":
                    if pilha.count < fundo { pilha.append([]) } else { excesso += 1 }
                    i += 1
                case ")":
                    if excesso > 0 { excesso -= 1 } else if pilha.count > 1 { let l = pilha.removeLast(); guardar(.lista(l)) }
                    i += 1
                case "\"":
                    var t = String.UnicodeScalarView()
                    i += 1
                    while i < u.count, u[i] != "\"" {
                        if u[i] == "\\", i + 1 < u.count { i += 1 }
                        t.append(u[i])
                        i += 1
                    }
                    i += 1
                    guardar(.dados(Data(String(t).utf8)))
                default:
                    var t = String.UnicodeScalarView()
                    var colchetes = 0
                    while i < u.count, colchetes > 0 || !" ()\"".unicodeScalars.contains(u[i]) {
                        if u[i] == "[" { colchetes += 1 } else if u[i] == "]" { colchetes -= 1 }
                        t.append(u[i])
                        i += 1
                    }
                    guardar(.palavra(String(t)))
                }
            }
        }
        while pilha.count > 1 { let l = pilha.removeLast(); pilha[pilha.count - 1].append(.lista(l)) }
        return pilha[0]
    }
}

/// A parte de texto de um email. Anexos e imagens nunca são baixados.
struct ParteDeTexto: Equatable {
    var numero: String
    var html: Bool
    var codificacao: String
    var charset: String

    static func escolher(_ estrutura: No) -> ParteDeTexto? {
        let todas = achar(estrutura, numero: "")
        return todas.first { !$0.html } ?? todas.first
    }

    private static func achar(_ n: No, numero: String) -> [ParteDeTexto] {
        let f = n.filhos
        guard let primeiro = f.first else { return [] }
        if case .lista = primeiro {
            return f.prefix { if case .lista = $0 { true } else { false } }.enumerated().flatMap { i, filho in
                achar(filho, numero: numero.isEmpty ? "\(i + 1)" : "\(numero).\(i + 1)")
            }
        }
        guard f.count > 6, primeiro.palavra?.uppercased() == "TEXT", let tipo = f[1].palavra?.uppercased(), tipo == "PLAIN" || tipo == "HTML",
              !f.dropFirst(8).contains(where: { $0.filhos.first?.palavra?.uppercased() == "ATTACHMENT" })
        else { return [] }
        let p = f[2].filhos
        let charset = stride(from: 0, to: p.count - 1, by: 2).first { p[$0].palavra?.uppercased() == "CHARSET" }.flatMap { p[$0 + 1].palavra }
        return [.init(numero: numero.isEmpty ? "1" : numero, html: tipo == "HTML", codificacao: f[5].palavra?.uppercased() ?? "7BIT", charset: charset ?? "utf-8")]
    }

    func texto(_ corpo: Data) -> String {
        let d = switch codificacao {
        case "BASE64": TextoDoEmail.base64(corpo)
        case "QUOTED-PRINTABLE": TextoDoEmail.quotedPrintable(corpo)
        default: corpo
        }
        let t = TextoDoEmail.decodificar(d, charset: charset)
        return TextoDoEmail.limpar(html ? TextoDoEmail.semHTML(t) : t)
    }
}
