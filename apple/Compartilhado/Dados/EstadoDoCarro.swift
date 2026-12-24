import Foundation

/// Tudo o que a tela Início precisa saber sobre o carro em um instante.
struct EstadoDoCarro: Equatable, Sendable {
    enum Combustivel: String, Sendable {
        case etanol = "Etanol"
        case gasolina = "Gasolina"
        case mistura = "Mistura"
    }

    enum Saude: Equatable, Sendable {
        case ok, atencao, perigo
    }

    var nome: String
    var situacao: String
    var minutosNaSituacao: Int
    /// Idade do dado: há quanto tempo o carro mandou a última leitura.
    var minutosDesdeALeitura: Int
    var autonomiaKm: Int
    /// De 0 a 1.
    var nivelDoTanque: Double
    var combustivel: Combustivel
    var local: String
    var resumoDeViagens: String
    var resumoDeCombustivel: String
    var saude: Saude
    var resumoDeSaude: String
}
