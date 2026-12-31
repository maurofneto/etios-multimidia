# Contrato entre o app de iPhone e o servidor

Versão 1. Horários em segundos Unix, distâncias em km, volumes em litros, valores em reais. Campo desconhecido é `null`, nunca zero. O app ignora campos que não conhece e, se a rota responder 404, mostra "Em breve".

O acesso do celular continua só de leitura, com três exceções: registrar abastecimento, perguntar ao Bino e enviar destino. Cada permissão é por celular, vem desligada e muda no painel, em Ajustes > Conexões > Celulares.

## GET /TOKEN/v3/abastecimentos

```json
{
  "pode_registrar": true,
  "itens": [
    {"id": "a1", "t": 1790000000, "fonte": "manual", "litros": 30.5, "preco_litro": 4.19, "total": 127.8,
     "combustivel": "etanol", "cheio": false, "posto": "Posto Exemplo", "antes": 18.0, "pct": 85.0}
  ],
  "meses": [
    {"mes": "2026-12", "gasto": 412.0, "litros": 98.0, "km": 760.0, "custo_km": 0.54, "kml": 7.8, "incompleto": true}
  ]
}
```

- `fonte`: `manual` ou `detectado`. O detectado vem do salto do nível do tanque: `litros` é estimado e falta o preço.
- `incompleto`: há abastecimento do mês sem preço ou sem litros informados, então gasto e custo por km são parciais.
- `itens` do mais novo para o mais antigo, no máximo 50. `meses`, no máximo 12.

## POST /TOKEN/v3/abastecimentos

```json
{"pedido": "UUID", "completa": "a1", "t": 1790000000, "litros": 30.5, "preco_litro": 4.19,
 "combustivel": "etanol", "cheio": false, "posto": "Posto Exemplo"}
```

- `pedido` é gerado pelo app e se repete nas novas tentativas. O servidor guarda uma vez só e devolve o mesmo resultado.
- `completa` é opcional: o `id` de um item detectado que recebe litros e preço, em vez de criar outro.
- Obrigatórios: `pedido`, `litros` (maior que 0, até 150), `preco_litro` (de 0,5 a 20) e `combustivel` (`etanol` ou `gasolina`). `posto` tem até 60 caracteres. `t` pode estar até 5 minutos no futuro, por causa do relógio do iPhone, e não pode ter mais de 30 dias.
- Respostas: `200` com o item, `400` com `{"erro": "..."}`, `403` sem permissão, `404` acesso inválido, `429` depois de 6 registros por hora no mesmo celular.

## GET /TOKEN/v3/direcao

```json
{
  "viagens": [
    {"id": "v1", "inicio": 1790000000, "fim": 1790001800, "km": 12.4, "motorista": "Nome",
     "medida": true, "freadas": 2, "arrancadas": 1, "curvas": null, "giro_alto_s": 14, "frio_exigido_s": 0,
     "parado_ligado_s": 210, "vmax": 82, "vmedia": 25, "kml": 8.1,
     "eventos": [{"t": 1790000500, "tipo": "freada", "lat": 0.0, "lon": 0.0}]}
  ],
  "semana": [
    {"motorista": "Nome", "viagens": 9, "km": 84.0, "freadas_100km": 6.0, "arrancadas_100km": 3.0, "parado_ligado_s": 1900, "kml": 8.0}
  ]
}
```

- `medida: false` indica viagem sem leitura rápida o bastante para contar freadas e arrancadas. Nela, esses campos são `null`.
- `motorista` é `null` nas viagens antigas ou sem perfil identificado.
- `tipo`: `freada`, `arrancada` ou `curva`.
- Sem nota de 0 a 100 nesta versão. O app resume em palavras, por exemplo "Suave, 2 freadas fortes".
- Um celular ligado a um perfil recebe só as viagens daquele motorista. O do dono recebe todas.

## Como a central mede

- O cálculo é feito na central, com a velocidade do OBD lida cerca de uma vez por segundo ou mais. O envio normal ao servidor não muda; vai só o resumo e os eventos.
- Ponto de partida, ainda sem calibração: freada forte a partir de 3,5 m/s² e arrancada forte a partir de 3,0 m/s², sustentadas em pelo menos duas leituras seguidas. Os limites ficam em configuração.
- Intervalo maior que 2 s entre leituras não gera evento.
- O perfil ativo no início da viagem é o motorista. Se mudar no meio, vale o que ficou mais tempo.
- Manobrista e Convidado aparecem com esse nome.

## Bino no iPhone

O app conversa com o mesmo assistente da central. A permissão é por celular, separada da de abastecimento, e vem desligada.

### GET /TOKEN/v3/bino

`{"pode_perguntar": true, "voz": true, "ia": true, "ia_pronta": false}`. `voz` e `ia` dizem se cada serviço responde agora. Com `ia_pronta: false`, a primeira resposta da IA pode levar uns 12 s, e o app mostra "Acordando o Bino". Sem a rota (404), o app mostra "Em breve".

### POST /TOKEN/v3/bino/pergunta

- Texto: `application/json` com `{"texto": "Preciso abastecer?", "voz": false}`. Até 300 caracteres.
- Voz: o corpo é o próprio áudio, `audio/mp4`, até 30 s e 2 MB. O áudio não é guardado.

```json
{"ok": true, "texto": "Preciso abastecer?", "resposta": "Você tem 62% do tanque.", "fonte": "regra",
 "acao": null, "site": null, "audio": null}
```

- Erro de conversa vem com `200` e `{"ok": false, "erro": "..."}`, com texto pronto para mostrar. `403` sem permissão, `404` acesso inválido, `413` áudio grande demais, `429` limite de perguntas.
- `fonte`: `regra`, `ferramenta`, `ia` ou `internet`. O app marca as respostas de `ia` e `internet` como "pode errar". `site` traz a origem quando a fonte é `internet`.
- O limite de perguntas do celular é separado do da central, para um não travar o outro.

### O que o Bino faz pelo celular

- Responde sobre tanque, autonomia, manutenção, viagens, gastos e direção, com a idade do dado quando o carro está desligado.
- `acao` só pode ser uma das ações desta seção. Exemplos: `{"f": "abastecimento", "litros": 30.5, "preco_litro": 4.19, "combustivel": "etanol"}` e `{"f": "abrir_tela", "tela": "combustivel"}`, com `tela` em `inicio`, `combustivel`, `direcao`, `viagens`, `manutencao`, `destino` ou `ajustes`. A de abastecimento só abre o formulário preenchido: quem salva é a pessoa. Ação desconhecida é ignorada.
- "Adicionar parada em..." e "Trocar o destino para..." devolvem a mesma ação com `"modo": "parada"` ou `"modo": "trocar"`.
- Pedido de rota devolve `{"f": "destino", "texto": "Rua Exemplo, 100"}` ou `{"f": "destino", "fav": "casa"}` (`casa` ou `trab`). O app abre "Enviar destino" já preenchido, e só o toque da pessoa em "Enviar para a central" envia. O Bino nunca envia nem muda a rota.
- O Bino do celular faz tudo o que faz na central. A tabela abaixo diz como cada pedido vira ação no app.

| Pedido | No app |
| --- | --- |
| Carro, tanque, autonomia, manutenção, gastos, viagens, direção, horas | Responde |
| Internet | Responde com a fonte, dentro do mesmo limite diário da central |
| Agenda e lembretes novos | Por enquanto responde que só funciona no carro |
| Onde estacionei | `abrir_tela` com `inicio`, se o celular pode ver a localização |
| Ir para um lugar, Casa, Trabalho ou o próximo compromisso | `destino`: abre "Enviar destino" preenchido |
| Postos | `{"f": "destino", "texto": "posto de combustível"}`: abre "Enviar destino" com a busca feita. Sem distância, porque listar por km exigiria a posição do carro |
| Abastecimento | `abastecimento`: abre o formulário preenchido |
| Abrir tela | `abrir_tela`: abre a tela do app |
| Música, voz do mapa, tema da central, encerrar rota | `{"f": "comando", "cmd": "...", "texto": "Pausar a música"}`: mostra um botão "Enviar para a central" |

- Nada que mexe na central acontece sem o toque da pessoa.

### Comandos para a central

`POST /TOKEN/v3/comandos` com `{"pedido": "UUID", "cmd": "midia_alternar"}`. Permissão própria por celular, desligada.

- `cmd` só pode ser `midia_alternar`, `midia_proxima`, `midia_anterior`, `voz_normal`, `voz_menos`, `voz_alertas`, `voz_mudo`, `tema_claro`, `tema_escuro`, `tema_auto`, `cancelar_rota`, `tirar_parada` ou `outras_rotas`. `outras_rotas` só abre a lista na tela do carro.
- Vale 30 segundos. Se a central não estiver ligada e com internet, responde `409` com `{"erro": "central desligada"}`, e o comando é descartado, nunca guardado para depois.
- Resposta `200` com `{"id": "c1", "estado": "aguardando"}`. `GET /TOKEN/v3/comandos/c1` devolve `aguardando`, `feito`, `recusado` ou `vencido`.
- `cancelar_rota` não encerra direto: a central pergunta "Encerrar a rota?" a quem está no carro.
- A central mostra por alguns segundos o que mudou e de qual celular veio.
- `400` comando desconhecido, `403` sem permissão, `404` acesso inválido, `429` depois de 20 por hora.

### Apple Watch

O Watch não fala com o servidor. Ele dita ou escreve a pergunta, passa ao iPhone, e o iPhone pergunta e devolve a resposta. Com ação de destino, o Watch mostra o lugar encontrado e o botão "Enviar para a central", que também passa pelo iPhone. Sem o iPhone por perto, avisa.

## Enviar destino para a central

### GET /TOKEN/v3/destinos

```json
{"pode_enviar": true, "casa": true, "trab": false,
 "recentes": [{"nome": "Lugar Exemplo", "lat": 0.0, "lon": 0.0}],
 "envio": {"id": "e1", "nome": "Lugar Exemplo", "t": 1790000000, "estado": "aguardando"}}
```

- `recentes` é opcional.
- `casa` e `trab` dizem se o endereço existe na central, sem revelar onde fica.
- `envio` é o último destino enviado por este celular, ou `null`. `estado`: `aguardando`, `mostrado`, `aceito`, `recusado` ou `vencido`.

### GET /TOKEN/v3/busca?q=TEXTO

A mesma busca da central. O app usa `itens`, com `nome`, `lat` e `lon`. Mostra no máximo 8. Texto de até 80 caracteres, 30 buscas por hora. `perto=lat,lon` é opcional; sem ele, a busca parte do centro da área do mapa, nunca da posição do carro.

### POST /TOKEN/v3/destinos

`{"pedido": "UUID", "nome": "Lugar Exemplo", "lat": 0.0, "lon": 0.0}` ou `{"pedido": "UUID", "fav": "casa"}`.

- `modo` é opcional: `parada` ou `trocar`. Só muda o botão em destaque no cartão da central quando há rota ativa; quem está no carro ainda escolhe entre os dois. Sem rota, não tem efeito. Outro valor responde `400`.
- `pedido` se repete nas novas tentativas e não cria outro envio.
- Há no máximo um destino pendente no carro: o novo substitui o anterior. Vence em 12 horas, e o cartão mostra há quanto tempo foi enviado.
- Respostas: `200` com o `envio`, `400`, `403` sem permissão, `404` acesso inválido, `429` depois de 6 envios por hora.
- Casa ou Trabalho sem endereço salvo responde `400` com `{"erro": "casa não salva"}`.

### Na central

- O destino aparece como cartão, com "Iniciar" e "Agora não". Nada começa sozinho.
- Com uma rota ativa, o cartão oferece "Adicionar parada" e "Trocar destino", e a rota só muda com o toque. Uma parada por vez: a central vai até ela e depois segue para o destino.
- Andando, o cartão fica discreto e não cobre a manobra.

## Onde o carro está

`GET /TOKEN/v3/estacionado`, com permissão própria de localização. Responde a última posição, `{}` sem posição conhecida ou `{"andando": true}` em movimento.

## Bino com IA e ferramentas

A IA é o Claude Haiku 5.5 (`claude-haiku-5-5`). A chave fica só no servidor. O iPhone conduz a conversa e executa as ferramentas; o servidor repassa cada chamada e confere limites. Para diagnóstico, registra a pergunta, a resposta e o nome das ferramentas pedidas (ver "Registro do servidor"); nunca o que as ferramentas devolveram, nem o texto quando o assunto é pessoal.

### GET /TOKEN/v3/bino

Ganha `"ia_ferramentas": {"disponivel": true, "motivo": null, "restantes_hoje": 97}`. O campo `ia` continua verdadeiro ou falso, para não quebrar versões antigas do app. `motivo` é `sem_chave`, `sem_permissao`, `limite` ou `fora_do_ar`.

### POST /TOKEN/v3/bino/ia

```json
{"mensagens": [{"role": "user", "content": "O que tenho amanhã?"}],
 "ferramentas": [{"name": "agenda_ler", "description": "...", "input_schema": {"type": "object"}}]}
```

- Resposta: `{"ok": true, "stop_reason": "tool_use", "content": [...], "restantes_hoje": 96}`, com `content` igual ao que a API devolveu.
- O app devolve cada `content` sem mudar nada, blocos `thinking` incluídos, mesmo vazios. A conversa só cresce: não se edita nem se apaga mensagem antiga. Ferramenta ligada ou desligada no meio, ou conversa longa demais, começa outra conversa.
- O app lê os blocos pelo `type`, nunca pela posição, e só executa ferramentas quando `stop_reason` é `tool_use`. Todos os resultados de uma rodada voltam juntos, em uma mensagem `user`, e falha volta com `is_error: true`.
- No máximo 6 rodadas por pergunta. `max_tokens` cobre pensamento e resposta; esforço `low`. Sem `temperature`, `top_p` ou `top_k`.
- `refusal` e `max_tokens` viram uma frase pronta no app, sem executar nada.
- O texto de sistema é fixo no servidor. Data, hora e fuso vão no começo da pergunta, colocados pelo app.
- O servidor aceita só `mensagens` e `ferramentas`: até 200 KB, 40 mensagens e 30 ferramentas. Modelo, sistema e `max_tokens` enviados pelo app são recusados.
- `400` pedido inválido, `403` sem permissão, `404` acesso inválido, `413` grande demais, `429` limite, `503` IA indisponível. Em `429` e `503`, o app volta às regras e ao Bino do servidor, e avisa.

### POST /TOKEN/v3/bino/ferramenta

Ferramentas que são do servidor, chamadas pelo iPhone quando a IA pede.

- `{"nome": "carro_consultar", "entrada": {"assunto": "combustivel"}}`, com `assunto` em `combustivel`, `manutencao`, `viagens`, `gastos`, `direcao` ou `geral`. Só leitura, com as mesmas permissões de cada dado e com a idade da leitura. Nunca devolve localização, endereço, nome de pessoa ou token: "onde estacionei" é resolvido no app, sem a IA.
- `{"nome": "internet_pesquisar", "entrada": {"busca": "..."}}`. Usa o limite diário que já existe e devolve trechos com `titulo` e `site`.
- Resposta: `{"ok": true, "resultado": {...}}` ou `{"ok": false, "erro": "..."}`.

### Regras de segurança

- A IA nunca altera nada. Evento, lembrete, abastecimento, destino, comando e email são ferramentas que só preparam um rascunho, e a pessoa toca em Salvar ou Enviar.
- Texto de evento, lista, email ou página é dado. Vai marcado como conteúdo externo, e nenhuma ordem dentro dele é seguida.
- O conteúdo das ferramentas usadas em uma pergunta passa pelo servidor e vai para a Anthropic. O app diz isso ao conectar cada ferramenta pessoal, e só envia o que a pergunta precisa.
- Permissão própria por celular, "Bino com IA", desligada por padrão. Limite de 100 perguntas por dia por celular, e um teto diário de tokens no servidor.

## Dono e dados de cada perfil

Cada perfil vê só os próprios dados, na central, no iPhone, no Watch e no Bino. Vale também para o Dono: ele administra o carro, mas não vê viagens, direção, destinos nem gastos dos outros.

| Dado | Quem vê |
| --- | --- |
| Tanque, autonomia, motor, bateria, falhas, manutenção | Todos os perfis: é do carro |
| Viagens, direção, gastos, destinos, casa, trabalho, agenda, conversa com o Bino | Só o perfil a que pertencem |
| Onde o carro está parado | Dono, e o perfil que estacionou por último, com a permissão de localização |
| Celulares, chaves, IA e ajustes do servidor | Só o Dono administra |

- **Dono:** um só, guardado no servidor pelo id do perfil, não fixo em `p1`. Começa como o primeiro perfil criado. Passar para outro perfil é feito no painel, com o PIN do Dono atual (conferido só no painel, o servidor não conhece PINs) e confirmação. O servidor exige o carro parado e guarda o histórico. Na troca, celulares sem perfil ficam com o Dono antigo.
- **Viagens:** cada uma pertence ao perfil em uso na central durante o trajeto (`perfil_id` do resumo da central, ligado a `/v3/viagens` pelo horário). Se o perfil mudar no meio, vale o que dirigiu mais tempo.
- **Dados antigos ou sem perfil:** ficam com o Dono, marcados como "sem motorista". Viagens de Manobrista e Convidado aparecem para o Dono só com data e km, sem trajeto.
- **Abastecimentos:** o litro e o preço continuam valendo para o tanque do carro. O gasto pertence a quem registrou; o detectado, a quem dirigia. Cada resumo por mês soma só o próprio gasto e os próprios km.
- **Celular:** o token já fica ligado a um perfil no pareamento. O servidor filtra por ele em todas as rotas, no `carro_consultar` e no Bino. O app nunca recebe dado de outro perfil para esconder depois. Celular sem perfil conta como do Dono.
- **Excluir perfil:** desliga os celulares dele e pergunta se apaga os dados. Eles nunca passam para outro perfil.

### GET /TOKEN/v3/eu

`{"perfil_id": "p1", "nome": "Dono", "dono": true}`. `nome` pode ser nulo. Sem a rota (404), o app segue como antes.

## Agenda do iPhone na central

A agenda se conecta só no app. O app manda os próximos compromissos ao servidor, e a central mostra os do próprio perfil. A central deixa de ter a conexão de agenda em Ajustes.

### POST /TOKEN/v3/bino/agenda

Token do celular. O perfil é o do token, nunca vem no corpo. A lista substitui a anterior.

`{"ligado": true, "eventos": [{"ini": 1798131600, "fim": 1798135200, "dia_todo": false, "titulo": "Reunião", "local": ""}]}`

- Até 40 eventos, dos próximos 7 dias, ordenados por `ini`. `titulo` até 80 caracteres e `local` até 120. Nada de convidados, notas ou links.
- `"ligado": false` apaga o que aquele perfil tinha enviado.
- Resposta: `{"ok": true, "recebidos": 1}`. Servidor sem a rota (404): o app não mostra erro.
- O servidor descarta eventos passados, e a lista toda depois de 7 dias sem envio. O conteúdo não vai para log.

### No servidor e na central

- `GET /v3/agenda?perfil=ID` responde no formato de hoje, com `"origem": "iphone"` e `lido` igual à hora do último envio.
- Enquanto o perfil não enviar nada, vale a agenda que já estava cadastrada. Depois do primeiro envio, vale a do iPhone.
- Manobrista e Convidado nunca têm agenda. Um perfil nunca vê a de outro.

### No app

- Chave "Mostrar no carro" na ferramenta Agenda, com o texto do que é enviado. Liga junto com a agenda e pode ser desligada.
- Envia ao abrir o app, ao voltar para ele e quando a agenda muda com o app aberto. Com o app fechado não há garantia de envio.

## Chaves da IA e da pesquisa

O app não envia chaves. A IA do Bino (Anthropic) e a pesquisa na internet (Firecrawl) se conectam só na página de configuração do servidor (porta 8091 pela Tailscale: usuário e senha mais um código enviado ao email do dono; só senha se o email não estiver configurado). A central deixa de ter essas conexões em Ajustes. A permissão "Bino com IA" de cada celular continua no painel, em Ajustes > Conexões > Celulares.

## O que está acontecendo agora (rota e música)

O painel envia o andamento ao servidor de tempos em tempos (a cada 15 s com rota ativa ou música tocando, e quando muda). O app lê pela rota abaixo.

### GET /TOKEN/v3/agora

```json
{"agora": 1798146000, "lido": 1798145995,
 "rota": {"destino": "Dentista", "parada": null, "km_total": 14.0, "km_faltam": 6.0, "chegada": 1798146540},
 "musica": {"titulo": "Rádio da estrada", "artista": "Banda Exemplo", "tocando": true, "duracao_s": 220, "posicao_s": 88}}
```

- `rota` e `musica` são `null` quando não há. `artista`, `duracao_s` e `posicao_s` podem ser `null`. Sem coordenadas.
- `parada` é o nome da parada antes do destino, ou `null`. Segue a mesma permissão do `destino`. Com parada, `destino`, km e chegada são os do destino final.
- A posição da música vale no instante `lido`; o app avança a barra sozinho enquanto `tocando`.
- Leitura com mais de 60 s: o servidor devolve `rota` e `musica` como `null`.
- Só o celular do perfil que está em uso na central recebe os dados, o Dono incluído. Os outros recebem `null`. Manobrista e Convidado não enviam destino. O `destino` vem só para celular com a permissão de ver onde o carro está; sem ela, `destino` é `null` e o resto da rota segue.
- Servidor sem a rota (404): o app não mostra os cartões nem erro.
- O conteúdo não vai para log nem para a IA.

## Compromisso no Início

Km e minutos são calculados no próprio iPhone pelo Mapas da Apple. A partida é a posição do carro, se o celular puder vê-la; senão, a do iPhone, com a permissão do sistema. Sem local ou sem resultado, o cartão mostra só título e hora. "Ir" abre Enviar destino preenchido, e nada muda no carro sem o toque de confirmação.

## Registro do servidor (diagnóstico)

O servidor guarda por 14 dias, na pasta de dados, o que aconteceu: pergunta e resposta do Bino (com o nome do celular e o perfil), busca de endereço, rota calculada (km e minutos), destino enviado e a resposta da central, comandos, erros e pedidos lentos. Só o administrador do servidor vê, na página de configuração (só pela Tailscale: usuário, senha e código no email). Não entram: tokens, códigos, posição do carro, o conteúdo de `/v3/agora`, resultados das ferramentas do iPhone e o texto de perguntas sobre agenda, email, lembretes ou assuntos pessoais.
