# Contrato entre o app de iPhone e o servidor: abastecimento e direção

Versão 1. Horários em segundos Unix, distâncias em km, volumes em litros, valores em reais. Campo desconhecido é `null`, nunca zero. O app ignora campos que não conhece e, se a rota responder 404, mostra "Em breve".

O acesso do celular continua só de leitura, com uma exceção: `POST /TOKEN/v3/abastecimentos`. A permissão é por celular, vem desligada e muda no painel, em Ajustes > Conexões > Celulares.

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
- Obrigatórios: `pedido`, `litros` (maior que 0, até 150), `preco_litro` (de 0,5 a 20) e `combustivel` (`etanol` ou `gasolina`). `posto` tem até 60 caracteres. `t` não pode estar no futuro nem ter mais de 30 dias.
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
