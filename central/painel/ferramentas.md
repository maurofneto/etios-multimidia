# Ferramentas do Bino, o copiloto (etapa 8.54)

Como funciona: o homelab DECIDE e o painel EXECUTA, com as mesmas funções da tela.
1. Regras fixas (rápido, sem IA) reconhecem os comandos comuns.
2. Se a frase parece um comando e nenhuma regra pegou, a IA (gemma3:4b) só escolhe UMA ferramenta da lista e devolve JSON validado; nada fora da lista é executado.
3. Perguntas abertas seguem para a IA com os fatos do carro, como antes.

Risco: ler = executa; reversível = executa e avisa; confirmar = pergunta "Sim/Não" (botão grande ou "sim" por voz, 20 s).
Nunca: ligar, mandar mensagem, pagar, compartilhar localização. Tudo vai para os logs (categoria cop).

| ferramenta | o que faz | risco | status |
|---|---|---|---|
| navegar | levar para endereço, Casa, Trabalho, próximo compromisso; inicia a navegação após o "sim" | confirmar | ativo |
| cancelar_rota | encerra a navegação | confirmar | ativo |
| postos | postos no caminho (com rota) ou perto | ler | ativo |
| midia | tocar/pausar, próxima, anterior (app 0.16+) | reversível | ativo |
| tocar | "toca X de Y" toca no Spotify da central; "a música que fala…" descobre o nome na internet antes (app 0.27) | reversível | ativo |
| abrir_tela | Início, Mapa, Viagem, Carro, Mídia, Ajustes | ler | ativo |
| tema | tela clara, escura, automática | reversível | ativo |
| voz_mapa | voz normal, menos falante, só alertas, muda | reversível | ativo |
| horas | horas e data | ler | ativo |
| carro | tanque, autonomia, motor, bateria, manutenção, gastos, agenda, quanto falta | ler | ativo |
| volume | volume da mídia e da voz, mudo | reversível | em breve (ponte do app) |
| abastecimento | registrar abastecimento por voz | confirmar | em breve |
| parada | parada no caminho (posto, restaurante) | confirmar | em breve |
| estacionei | onde o carro foi desligado | ler | em breve |
| notas | lembretes por voz | reversível | em breve |
| internet | pesquisa na internet pelo Firecrawl ("pesquisa …", ou pergunta com quem, qual, quando, quanto, como… que não seja do carro nem pessoal); resposta curta com a fonte na tela | ler | ativo com a chave (Ajustes → Conexões) |

Lista viva: GET /TOKEN/v3/ferramentas

## Pesquisa na internet (Firecrawl)
- Chave: colada no celular por QR (10 min, uso único, bloqueio por tentativas), gravada em /data/internet.json (600). Nunca volta ao painel nem vai para log. Alternativa: FIRECRAWL_API_KEY no .env.
- Custo: até INTERNET_LIMITE pesquisas por dia (padrão 30), cache de 1 h, até 5 resultados, só título e resumo (sem raspar páginas), 10 s de espera. Uso do dia em Ajustes → Conexões.
- Privacidade: vai só a pergunta limpa; pedidos com dados pessoais (minha casa, agenda, telefone, placa…) são recusados. Log: só contagem e tempo.
- Segurança: o conteúdo da web é dado, nunca instrução; nada é executado nem aberto a partir dele.
