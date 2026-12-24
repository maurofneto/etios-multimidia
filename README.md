# Bino

Multimídia para o carro: a central Android, o painel e os apps para iPhone e Apple Watch. O primeiro carro é um Toyota Etios 2018.

| Pasta | O que tem |
| --- | --- |
| `apple/` | Apps de iPhone e Apple Watch (SwiftUI) |
| `central/app/` | App Android da central: OBD, GPS, mídia e a tela do painel |
| `central/painel/` | Painel web e servidor que recebe as leituras do carro |
| `central/mapa/` | Scripts do servidor de mapas próprio (ladrilhos, rotas, busca), sem dados de mapa |
| `docs/` | Decisões e estudos |

## Segurança

Este repositório é público. Senhas, tokens, domínios e IPs do servidor, endereços de agenda, localização, trajetos, dados pessoais, bancos de dados e chaves de assinatura não entram no repositório, nem no histórico. Cada parte lê esses valores de um arquivo local ignorado pelo git. Se um segredo for enviado por engano, troque o segredo: apagar o arquivo não basta.

O receptor usa uma URL com token (`/SEU-TOKEN/...`): essa URL é segredo. Nunca commite `.env`, chaves de assinatura (`keys/`, `*.keystore`), APKs, bancos ou logs.

## Como as partes conversam

```
ELM327 --Bluetooth--> app da central --HTTPS--> receptor (servidor de casa) --> SQLite
                          |  WebView: painel3.html  <-- /SEU-TOKEN/v3
                          +-- voz (TTS), fala (STT) e IA local, configuráveis por variável de ambiente
```
Histórico de versões do app: `docs/CHANGELOG.md`.
