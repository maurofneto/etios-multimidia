/// O servidor do carro já responde a estas. Aparecem no cadastro para a pessoa saber o que o Bino usa.
final class FerramentaCentral: Ferramenta {
    let id = "central", nome = "Central", icone = "car.fill"
    let descricao = "Tanque, viagens, gastos, manutenção, destino e comandos. Responde pelo servidor do carro."
    let ligacao = LigacaoDaFerramenta.sempre
}

final class FerramentaInternet: Ferramenta {
    let id = "internet", nome = "Internet", icone = "globe"
    let descricao = "O servidor do carro pesquisa quando precisa e mostra a fonte."
    let ligacao = LigacaoDaFerramenta.sempre
}

final class FerramentaEmail: Ferramenta {
    let id = "email", nome = "Email", icone = "envelope.fill"
    let descricao = "Ler e escrever mensagens."
    let ligacao = LigacaoDaFerramenta.emBreve
}
