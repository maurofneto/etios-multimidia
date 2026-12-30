# Bino para iPhone e Apple Watch

App de iPhone (iOS 17+) e Apple Watch (watchOS 10+), em SwiftUI, para consultar o carro. O iPhone lê o painel da `central/`. Abastecimento, destino e comandos só são enviados com o toque da pessoa.

| Boas-vindas | Código | Início, claro | Início, escuro | Watch |
| --- | --- | --- | --- | --- |
| ![Boas-vindas](capturas/boas-vindas.png) | ![Código de 6 números](capturas/codigo.png) | ![Início no tema claro](capturas/iphone-light.png) | ![Início no tema escuro](capturas/iphone-dark.png) | ![Resumo no Watch](capturas/watch.png) |

As capturas usam dados inventados e ainda mostram o desenho anterior.

## Conectar ao carro

Sem ligação salva, o app abre nas boas-vindas. "Ver exemplo" mostra dados inventados e avisa isso na tela.

1. Toque em "Conectar ao carro" e aponte a câmera para o QR Code do painel (Ajustes > Conexões > Ligar celular).
2. Se preferir, toque em "Digitar os 6 números" e digite os 6 números que aparecem no painel. Sem câmera, o app já abre nessa tela.
3. Dê um nome ao carro ou toque em "Pular". O nome fica no iPhone e no Watch, e muda em Ajustes.

O código de 6 números não diz qual é o servidor, então o app o traz da configuração, descrita abaixo. O QR Code já traz o endereço e conecta direto. O app recusa QR que não seja de ligação ou que não use `https`.

O acesso recebido funciona como uma senha. Ele fica só no Keychain do iPhone, sem iCloud, e não vai para o Watch. O Keychain pode continuar guardado depois de apagar o app: para remover o acesso, use "Desconectar do carro" antes.

## Configuração local

Copie `Local.exemplo.xcconfig` para `Local.xcconfig`, na mesma pasta, e preencha:

- `SERVIDOR_DO_PAINEL`: o servidor usado pelo código de 6 números, sem `https://`.
- `DEVELOPMENT_TEAM`: a equipe de assinatura, para instalar no iPhone.

O git ignora o `Local.xcconfig`. Sem ele, o projeto compila e o app conecta só pelo QR Code.

### Contrato do código

- O QR contém `https://HOST/parear/CODIGO`, com 8 letras ou números. O código digitado tem 6 números. Nos dois casos o app faz `POST` em `https://HOST/parear/CODIGO` com `{"nome":"iPhone"}`.
- `200` traz `{"token":"..."}`, e o app passa a usar `https://HOST/token`. `404` é código vencido, usado ou inválido. `429` é excesso de tentativas.
- O servidor gasta o código ao responder. Por isso o token é guardado antes do teste. Se o painel não responder, "Testar de novo" usa o token guardado, sem repetir o `POST`.
- Um endereço que já estava em uso só é trocado depois que `/ultima` responde com o token novo.

## Telas

- Barra: Início, Mapa, Bino, Viagens e Carro. Ajustes abre pelo botão com a inicial, no topo do Início. Fica em `Bino/Telas/PrincipalView.swift`.
- O tema escuro é o padrão. O claro fica em Ajustes.
- Os atalhos do Início são até 4, escolhidos e ordenados em Ajustes (`Bino/Dados/Atalho.swift`).
- As ferramentas do Bino ficam dentro da tela dele, em Ajustes do Bino.
- O que o servidor ainda não faz aparece como "Em breve" ou não aparece.

## Carro 3D

O Início mostra um carro feito de formas simples, em `Bino/Telas/CarroView.swift`, com as medidas do desenho do painel. Arraste para os lados para girar. O ponto colorido mostra o nível do tanque e só aparece quando há leitura.

## Como lê o servidor

- Lê com `GET`, e só em `/ultima`, `/v3/tanque`, `/v3/consumo`, `/v3/ajustes`, `/v3/viagens`, `/v3/manutencao`, `/v3/abastecimentos`, `/v3/estacionado`, `/v3/direcao`, `/v3/bino`, `/v3/destinos`, `/v3/busca` e `/v3/eu`. A lista fica em `RotaDoPainel`, em `Bino/Servidor/EnderecoDoPainel.swift`.
- Com o app aberto, lê a última leitura, o lugar onde parou e o tanque a cada 30 s, e o resto a cada 2 min. Puxar a tela ou voltar ao app lê tudo.
- Recusa redirecionamentos e não usa cache nem cookies.
- `POST` só em duas partes: a troca do código (`TrocaDoCodigo.swift`) e as rotas de `RotaDeEnvio` (`EnvioAoPainel.swift`), que seguem `docs/contrato-iphone.md`: abastecimento, pergunta ao Bino, IA, ferramentas do servidor, agenda, destino e comando. Sem rede, o abastecimento fica no iPhone e é reenviado com o mesmo `pedido`, que o servidor guarda uma vez só.
- `/v3/eu` diz a que perfil o acesso pertence. Quem separa os dados é o servidor. Se o perfil mudar, o app apaga a última leitura, a fila de abastecimentos e a conversa, e avisa o Watch. Sem a rota, segue como antes.
- "Ver no Mapas" usa `/v3/estacionado`, que tem permissão própria no painel. Sem ela, o Início continua funcionando.
- Se o servidor falhar, mostra a última leitura real, com a idade dela e o erro. Essa leitura fica no iPhone sem a localização.
- A pergunta por voz vira texto no próprio iPhone. Se ele não reconhecer pt-BR sozinho, ou sem a permissão de Reconhecimento de Fala, a gravação vai só ao servidor do carro, que não a guarda, e a tela avisa.
- O Início mostra a rota e a música da tela do carro (`/v3/agora`) e o próximo compromisso, se a Agenda estiver conectada. O caminho até ele sai do Mapas da Apple, no iPhone, que recebe o local do compromisso e a posição do carro ou do iPhone.
- Agenda, Listas e Clima funcionam no iPhone, e a pessoa conecta cada um em Ajustes do Bino. Sem a IA, as perguntas sobre eles não vão ao servidor do carro, a não ser quando a pergunta foi gravada para ele transcrever. O Open-Meteo recebe só a cidade ou a posição arredondada para uma casa decimal.
- Com a IA ligada no painel, a pergunta e o resultado das ferramentas usadas passam pelo servidor do carro e vão para a Anthropic. Agenda, Listas e Email só entram com um aceite separado. A localização do iPhone e a do carro nunca entram. O laço fica em `Bino/IA/ConversaComIA.swift`, com até 6 rodadas, e a conversa fica só na memória.
- Resultado de ferramenta vai marcado como conteúdo externo. A IA só prepara rascunhos, e nada é salvo nem enviado sem o toque da pessoa.
- Sem a IA, com o limite do dia ou com erro, o Bino volta às regras locais e ao servidor, e a resposta diz isso.
- "Mostrar no carro", na ferramenta Agenda, manda ao painel título, horário e local de até 40 compromissos dos próximos 7 dias (`AgendaNoCarro.swift`). Links, emails, convidados e notas não vão. Trocar de carro ou de perfil desliga a chave. Painel sem a rota não mostra erro.
- Eventos e lembretes só são criados com o toque em Salvar. O app não apaga nem muda os que já existem.
- Email lê a caixa de entrada por IMAP com TLS, direto do iPhone ao provedor, com senha de app guardada só no Keychain. Só há comandos de leitura (`EXAMINE` e `BODY.PEEK`), em `Bino/Ferramentas/Email/`. Códigos de acesso e links são ocultados antes de ir para a IA. Escrever abre a tela de email do iPhone. Para outro provedor, inclua em `ProvedorDeEmail.todos`.
- "Ligar outra" conecta um serviço de fora por MCP (Streamable HTTP, versão 2026-07-28, com volta às versões de 2025), em `Bino/Ferramentas/Servicos/`. Só `https` com certificado válido, sem IP nem nome da rede local e sem redirecionamento. O endereço e a chave ficam só no Keychain, e desligar apaga tudo. OAuth ainda não funciona.
- As funções do serviço começam desligadas. Nome, descrição e parâmetros são texto de terceiros: o app limpa, encurta e prefixa com o id da ferramenta. Se algo mudar no serviço, a função desliga e a tela avisa. Cada chamada mostra um cartão com os dados e só sai com o toque da pessoa. "Não perguntar mais" existe só nas funções que o serviço declara como só leitura, e não vale depois que a IA leu agenda, listas ou email.
- Para acrescentar uma ferramenta, crie um tipo que siga `Ferramenta` em `Bino/Ferramentas/` e registre em `CadastroDeFerramentas.padrao`. Os parâmetros são JSON Schema, e quem escolhe a ferramenta fica atrás de `EscolheFerramenta`.
- O Watch recebe do iPhone só autonomia, tanque, horário da leitura e o nome do carro. Quando a pessoa pergunta por ele, recebe também a resposta do Bino e o nome dos lugares encontrados, sem coordenadas.

## Bino e Enviar destino

- As respostas do Bino são lidas só em `Bino/Dados/Conversa.swift`. Ação desconhecida é ignorada.
- Uma ação só abre a tela preenchida. Salvar e enviar dependem do toque da pessoa.
- Os comandos para a central são uma lista fechada, em `Bino/Servidor/ClienteDeComandos.swift`, que também consulta o estado em `/v3/comandos/ID`. A central ainda pergunta a quem está no carro.
- A conversa fica na memória e acaba quando o app fecha. O texto do servidor aparece como texto puro.
- A busca só acontece quando a pessoa pede, porque o servidor limita as buscas por hora. Essa busca não usa a localização do iPhone.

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
