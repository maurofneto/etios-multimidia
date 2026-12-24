# Bino para iPhone e Apple Watch

App de iPhone (iOS 17+) e Apple Watch (watchOS 10+), em SwiftUI, para consultar o carro. O iPhone lê o painel da `central/` e só consulta: não envia nem altera nada no servidor.

| Escuro | Claro | Watch |
| --- | --- | --- |
| ![Início no tema escuro](capturas/iphone-dark.png) | ![Início no tema claro](capturas/iphone-light.png) | ![Resumo no Watch](capturas/watch.png) |

As capturas usam dados inventados.

## Ligar ao carro

Sem endereço salvo, o app mostra dados de exemplo e avisa isso na tela. Em "Ligar ao carro" há três caminhos:

1. **Ler QR Code**: no painel do carro, abra Ajustes > Conexões > Ligar celular e aponte a câmera. O app mostra o servidor e pede confirmação antes de enviar algo.
2. **Digitar código**: o endereço do painel, como `carro.exemplo.com`, e o código de 8 letras ou números que aparece junto do QR.
3. **Opção avançada**: colar o endereço completo que abre o painel, em `https`.

O endereço completo contém o token e funciona como uma senha. Ele fica só no Keychain do iPhone, sem iCloud, e não vai para o Watch. O Keychain pode continuar guardado depois de apagar o app: para remover o endereço, use "Desconectar do carro" antes.

### Contrato do código

- O QR contém `https://HOST/parear/CODIGO`. O app faz `POST` nesse endereço com `{"nome":"iPhone"}`.
- `200` traz `{"token":"..."}`, e o app passa a usar `https://HOST/token`. `404` é código vencido, usado ou inválido. `429` é excesso de tentativas.
- O servidor gasta o código ao responder. Por isso o token é guardado antes do teste. Se o painel não responder, "Testar de novo" usa o token guardado, sem repetir o `POST`.
- Um endereço que já estava em uso só é trocado depois que `/ultima` responde com o token novo.

## Como lê o servidor

- Fora a troca do código, em `Bino/Servidor/TrocaDoCodigo.swift`, só faz `GET`, e só em `/ultima`, `/v3/tanque`, `/v3/consumo`, `/v3/ajustes`, `/v3/viagens` e `/v3/manutencao`. A lista fica em `RotaDoPainel`, em `Bino/Servidor/EnderecoDoPainel.swift`.
- Com o app aberto, lê a última posição e o tanque a cada 30 s, e o resto a cada 2 min. Puxar a tela ou voltar ao app lê tudo.
- Recusa redirecionamentos e não usa cache nem cookies.
- Se o servidor falhar, mostra a última leitura real, com a idade dela e o erro. Essa leitura fica no iPhone sem a localização.
- O Watch recebe do iPhone só autonomia, tanque e horário da leitura.

## Pastas

- `Bino/Servidor/`: endereço, Keychain, cliente e leitura das respostas.
- `Bino/Dados/`: modelos e dados de exemplo.
- `Bino/Telas/`: telas do iPhone.
- `Bino/Relogio/`: envio ao Watch.
- `BinoWatch/`: app do Watch, instalado junto com o do iPhone.
- `Compartilhado/`: cores, textos e o resumo usado pelos dois apps.
- `BinoTests/`: testes das respostas, do endereço e do cliente.
- `project.yml`: origem do projeto do Xcode. Depois de mudar esse arquivo ou criar arquivos novos, rode `xcodegen generate`.

## Testar com um servidor local

Rode `central/painel/app.py` com um `CARRO_TOKEN` inventado e um `CARRO_DB` numa pasta temporária. Na versão Debug, o app aceita `http` só para `localhost` e `127.0.0.1`. A versão Release aceita apenas `https`.

O simulador não tem câmera. Na versão Debug, a variável de ambiente `BINO_QR_DE_TESTE` faz o papel do texto lido no QR Code.

Endereço do servidor, token e senha não devem entrar no código, nos testes nem nas capturas.

Bino é um projeto da Furigo Neto Tecnologia.
