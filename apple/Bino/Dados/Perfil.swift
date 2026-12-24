import Foundation

/// Resposta de `/v3/eu`: o perfil a que o acesso deste iPhone pertence. O filtro dos dados é do servidor.
struct Perfil: Decodable, Equatable, Sendable {
    let perfil_id: String?
    var nome: String?
    var dono: Bool?

    var nomeLimpo: String? {
        nome.map { String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix(30)) }.flatMap { $0.isEmpty ? nil : $0 }
    }

    var frase: String { nomeLimpo.map { "Este iPhone usa o perfil \($0)" } ?? "Este iPhone usa um perfil sem nome" }
}
