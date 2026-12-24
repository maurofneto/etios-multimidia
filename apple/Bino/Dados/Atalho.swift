import Foundation

/// O que pode ficar nos botões redondos do Início. A pessoa escolhe em Ajustes.
enum Atalho: String, CaseIterable, Identifiable, Sendable {
    case destino, abastecer, musica, escurecer, clarear, tanque, saude, direcao, central

    static let chave = "atalhosDoInicio", maximo = 4
    static let padrao = "destino,abastecer,musica,escurecer"

    var id: String { rawValue }

    var nome: String {
        switch self {
        case .destino: "Destino"
        case .abastecer: "Abastecer"
        case .musica: "Música"
        case .escurecer: "Escurecer"
        case .clarear: "Clarear"
        case .tanque: "Tanque"
        case .saude: "Saúde"
        case .direcao: "Direção"
        case .central: "Tela"
        }
    }

    /// Por extenso, na lista dos Ajustes.
    var descricao: String {
        switch self {
        case .destino: "Enviar destino"
        case .abastecer: "Registrar abastecimento"
        case .musica: "Pausar ou tocar música"
        case .escurecer: "Escurecer a tela do carro"
        case .clarear: "Clarear a tela do carro"
        case .tanque: "Ver o tanque"
        case .saude: "Ver a saúde"
        case .direcao: "Ver a direção"
        case .central: "Tela do carro"
        }
    }

    var icone: String {
        switch self {
        case .destino: "location.fill"
        case .abastecer: "fuelpump.fill"
        case .musica: "playpause.fill"
        case .escurecer: "moon.fill"
        case .clarear: "sun.max.fill"
        case .tanque: "gauge.with.needle"
        case .saude: "wrench.and.screwdriver.fill"
        case .direcao: "steeringwheel"
        case .central: "display"
        }
    }

    /// Nulo para o atalho que só abre uma tela.
    var comando: Comando? {
        switch self {
        case .musica: .midia_alternar
        case .escurecer: .tema_escuro
        case .clarear: .tema_claro
        default: nil
        }
    }

    /// Guardado como "destino,tanque". O que não existe mais ou se repete sai da lista.
    static func ler(_ texto: String) -> [Atalho] {
        var vistos = Set<Atalho>()
        return Array(texto.split(separator: ",").compactMap { Atalho(rawValue: String($0)) }.filter { vistos.insert($0).inserted }.prefix(maximo))
    }

    static func escrever(_ lista: [Atalho]) -> String { lista.map(\.rawValue).joined(separator: ",") }
}

/// Escuro é o padrão. A pessoa muda em Ajustes.
enum Aparencia: String, CaseIterable, Identifiable {
    case escuro, claro

    static let chave = "aparencia"
    var id: String { rawValue }
    var nome: String { self == .escuro ? "Escuro" : "Claro" }
}
