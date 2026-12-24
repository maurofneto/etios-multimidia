import Foundation

struct ResumoDeEmail: Equatable, Sendable {
    var validade: String
    var uid: UInt32
    var remetente: String
    var assunto: String
    var data: Date?
    var lido: Bool

    var id: String { "\(validade).\(uid)" }
}

struct EmailLido: Equatable, Sendable {
    var resumo: ResumoDeEmail
    var texto: String
}

/// Tira o texto de um email sem abrir links, imagens nem HTML.
enum TextoDoEmail {
    static func utf8OuLatin1(_ d: Data) -> String { String(data: d, encoding: .utf8) ?? String(data: d, encoding: .isoLatin1) ?? "" }

    static func decodificar(_ d: Data, charset: String) -> String {
        let nome = charset.lowercased()
        // Um corte no meio de um caractere não perde o resto.
        if nome == "utf-8" || nome == "us-ascii" || nome == "utf8" { return String(data: d, encoding: .utf8) ?? (nome == "us-ascii" ? utf8OuLatin1(d) : String(decoding: d, as: UTF8.self)) }
        let c = CFStringConvertIANACharSetNameToEncoding(nome as CFString)
        guard c != kCFStringEncodingInvalidId else { return utf8OuLatin1(d) }
        return String(data: d, encoding: .init(rawValue: CFStringConvertEncodingToNSStringEncoding(c))) ?? utf8OuLatin1(d)
    }

    static func base64(_ d: Data) -> Data {
        let limpo = d.filter { ($0 >= 48 && $0 <= 57) || ($0 >= 65 && $0 <= 90) || ($0 >= 97 && $0 <= 122) || $0 == 43 || $0 == 47 }
        // O pedaço baixado pode terminar no meio de um grupo.
        let resto = limpo.count % 4
        return Data(base64Encoded: resto == 1 ? limpo.dropLast() : limpo + Data(repeating: 61, count: (4 - resto) % 4)) ?? Data()
    }

    static func quotedPrintable(_ d: Data, sublinhado: Bool = false) -> Data {
        let b = [UInt8](d)
        var r = Data(), i = 0
        func hex(_ c: UInt8) -> UInt8? { Character(UnicodeScalar(c)).hexDigitValue.map(UInt8.init) }
        while i < b.count {
            if b[i] == 61 {
                if i + 1 < b.count, b[i + 1] == 10 { i += 2; continue }
                if i + 2 < b.count, b[i + 1] == 13, b[i + 2] == 10 { i += 3; continue }
                if i + 2 < b.count, let x = hex(b[i + 1]), let y = hex(b[i + 2]) { r.append(x << 4 | y); i += 3; continue }
            }
            r.append(sublinhado && b[i] == 95 ? 32 : b[i])
            i += 1
        }
        return r
    }

    /// Um campo do cabeçalho, com "=?utf-8?B?...?=" já traduzido.
    static func campo(_ nome: String, em cabecalho: Data) -> String {
        let linhas = utf8OuLatin1(cabecalho).replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: #"\n[ \t]+"#, with: " ", options: .regularExpression)
        guard let l = linhas.split(separator: "\n").first(where: { $0.lowercased().hasPrefix("\(nome.lowercased()):") }) else { return "" }
        let t = palavrasCodificadas(String(l.dropFirst(nome.count + 1)))
        return String(limpar(t).replacingOccurrences(of: "\n", with: " ").prefix(200))
    }

    private static func palavrasCodificadas(_ texto: String) -> String {
        let padrao = try! NSRegularExpression(pattern: #"=\?([^?\s*]+)(?:\*[^?\s]*)?\?([BbQq])\?([^?]*)\?="#)
        let t = texto as NSString
        var r = "", fim = 0, junto = Data(), charset = ""
        func soltar() { r += decodificar(junto, charset: charset); junto = Data() }
        for m in padrao.matches(in: texto, range: NSRange(location: 0, length: t.length)) {
            let entre = t.substring(with: NSRange(location: fim, length: m.range.location - fim))
            let novo = t.substring(with: m.range(at: 1))
            // Só espaço entre duas palavras codificadas não faz parte do texto, e uma letra pode vir dividida entre elas.
            let emenda = !charset.isEmpty && entre.allSatisfy(\.isWhitespace)
            if !emenda || novo.lowercased() != charset.lowercased() { soltar() }
            if !emenda { r += entre }
            charset = novo
            let d = Data(t.substring(with: m.range(at: 3)).utf8)
            junto += t.substring(with: m.range(at: 2)).lowercased() == "b" ? base64(d) : quotedPrintable(d, sublinhado: true)
            fim = m.range.location + m.range.length
        }
        soltar()
        return r + t.substring(from: fim)
    }

    static func semHTML(_ html: String) -> String {
        func trocar(_ t: String, _ p: String, _ por: String) -> String { t.replacingOccurrences(of: p, with: por, options: [.regularExpression, .caseInsensitive]) }
        var t = trocar(html, #"<!--[\s\S]*?(?:-->|$)"#, "")
        t = trocar(t, #"<(script|style|head|title)\b[\s\S]*?(?:</\1\s*>|$)"#, "")
        t = trocar(t, #"\s+"#, " ")
        t = trocar(t, #"<(?:br|/p|/div|/tr|/li|/h[1-6]|/table)\b[^>]*>"#, "\n")
        t = trocar(t, #"</t[dh]\b[^>]*>"#, " ")
        t = trocar(t, #"<[^>]*(?:>|$)"#, "")
        return entidades(t)
    }

    private static let nomes: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ", "copy": "©", "reg": "®", "ndash": "–", "mdash": "—", "hellip": "…", "bull": "•",
        "aacute": "á", "agrave": "à", "acirc": "â", "atilde": "ã", "eacute": "é", "ecirc": "ê", "iacute": "í", "oacute": "ó", "ocirc": "ô", "otilde": "õ", "uacute": "ú", "ccedil": "ç",
        "Aacute": "Á", "Agrave": "À", "Acirc": "Â", "Atilde": "Ã", "Eacute": "É", "Ecirc": "Ê", "Iacute": "Í", "Oacute": "Ó", "Ocirc": "Ô", "Otilde": "Õ", "Uacute": "Ú", "Ccedil": "Ç",
        "ordf": "ª", "ordm": "º", "deg": "°", "zwnj": "", "shy": "", "rsquo": "’", "lsquo": "‘", "rdquo": "”", "ldquo": "“", "euro": "€",
    ]

    private static func entidades(_ texto: String) -> String {
        let padrao = try! NSRegularExpression(pattern: #"&(#[xX][0-9a-fA-F]{1,6}|#\d{1,7}|[a-zA-Z]{2,8});"#)
        let t = texto as NSString
        var r = "", fim = 0
        for m in padrao.matches(in: texto, range: NSRange(location: 0, length: t.length)) {
            r += t.substring(with: NSRange(location: fim, length: m.range.location - fim))
            let n = t.substring(with: m.range(at: 1))
            let numero = n.hasPrefix("#x") || n.hasPrefix("#X") ? UInt32(n.dropFirst(2), radix: 16) : n.hasPrefix("#") ? UInt32(n.dropFirst()) : nil
            r += numero.flatMap(UnicodeScalar.init).map { String(Character($0)) } ?? nomes[n] ?? t.substring(with: m.range)
            fim = m.range.location + m.range.length
        }
        return r + t.substring(from: fim)
    }

    /// Tira caracteres invisíveis, que esconderiam um código ou uma instrução, e linhas em branco repetidas.
    static func limpar(_ texto: String) -> String {
        let visiveis = texto.replacingOccurrences(of: "\r\n", with: "\n").unicodeScalars.filter {
            $0 == "\n" || $0 == "\t" || ![.control, .format, .privateUse, .surrogate, .unassigned].contains($0.properties.generalCategory)
        }
        return String(String.UnicodeScalarView(visiveis))
            .replacingOccurrences(of: #"[ \t\u00A0]+"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #" ?\n ?"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Tira de um email o que daria acesso a uma conta. Na dúvida, esconde.
enum SegredosDoEmail {
    static let marca = "[código oculto]"

    private static let assuntoDeAcesso = #"c[óo]digo|\bcode\b|verifica|verify|senha|password|passcode|\botp\b|\bpin\b|token|2fa|dois fatores|two[- ]factor|autentica|authenticat|confirm|\bacess[oae]|\blog ?in\b|sign[- ]?in|\bentrar\b|redefin|reset|recuper|recover|desbloque|unlock|ativa[rç]|activate|security|seguran[çc]a"#

    /// `contexto` é o assunto: o código pode estar no corpo, e a palavra "código" só no assunto.
    static func ocultar(_ texto: String, contexto: String = "") -> String {
        let deAcesso = contem(assuntoDeAcesso, "\(contexto)\n\(texto)")
        var t = links(texto, deAcesso: deAcesso)
        guard deAcesso else { return t }
        for (padrao, grupo) in [
            // "Senha: abc", "código é XKPQRT".
            (#"(?i)((?:senha|password|passcode|c[óo]digo|code|pin|token|otp)\b[^:\n]{0,40}:\s*)(?!\[)\S+"#, "$1"),
            (#"((?i:senha|password|passcode|c[óo]digo|code|pin|token|otp)\b[^\n]{0,30}?\s)[A-Z]{4,12}\b"#, "$1"),
            // Uma linha só com letras maiúsculas e números.
            (#"(?m)^(\s*)[A-Z0-9]{4,12}\s*$"#, "$1"),
            (#"()\b[A-Z0-9]{3,8}(?:-[A-Z0-9]{3,8})+\b"#, "$1"),
            // Quatro ou mais algarismos, mesmo separados por espaço, ponto, traço ou quebra de linha.
            (#"()(?:[A-Za-z]-)?\d(?:[\s.\-–]{0,3}\d){3,}"#, "$1"),
            // Letras e números misturados.
            (#"()\b(?=[A-Za-z0-9_-]*\d)(?=[A-Za-z0-9_-]*[A-Za-z])[A-Za-z0-9_-]{5,}"#, "$1"),
        ] {
            t = t.replacingOccurrences(of: padrao, with: "\(grupo)\(marca)", options: .regularExpression)
        }
        return t
    }

    /// Em email de acesso, nenhum link passa. Nos outros, fica só o site: o resto do link pode ter uma chave.
    private static func links(_ texto: String, deAcesso: Bool) -> String {
        let padrao = try! NSRegularExpression(pattern: #"(?i)\b(?:[a-z][a-z0-9+.-]{1,20}://|www\.)[^\s<>"]+"#)
        let t = texto as NSString
        var r = "", fim = 0
        for m in padrao.matches(in: texto, range: NSRange(location: 0, length: t.length)) {
            r += t.substring(with: NSRange(location: fim, length: m.range.location - fim))
            let link = t.substring(with: m.range)
            let site = URLComponents(string: link.lowercased().hasPrefix("www.") ? "https://\(link)" : link)?.host
            r += deAcesso || site == nil ? marca : "[link de \(site!)]"
            fim = m.range.location + m.range.length
        }
        return r + t.substring(from: fim)
    }

    private static func contem(_ p: String, _ t: String) -> Bool { t.range(of: p, options: [.regularExpression, .caseInsensitive]) != nil }
}
