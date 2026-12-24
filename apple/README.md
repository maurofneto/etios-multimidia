# Apps de iPhone e Apple Watch

App de iPhone (iOS 17+) e Apple Watch (watchOS 10+), em SwiftUI, para consultar o carro. Por enquanto mostra só dados de exemplo.

- `Compartilhado/Dados/LeitorDoCarro.swift`: protocolo de leitura. Para usar o servidor, crie outro tipo que o implemente e troque o `leitor` em `EtiosApp.swift` e `EtiosWatchApp.swift`.
- `Compartilhado/`: modelos, leitura de dados e cores, usados pelo iPhone e pelo Watch.
- `EtiosApp/`: app do iPhone.
- `EtiosWatch/`: app do Watch, instalado junto com o do iPhone.
- `project.yml`: origem do projeto do Xcode. Depois de mudar esse arquivo ou criar arquivos novos, rode `xcodegen generate`.

Endereço do servidor, token e senha não devem entrar no código.
