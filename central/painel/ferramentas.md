# Ferramentas do Copiloto (etapa 8.52)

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
| internet | pesquisa na internet | ler | depende de decisão |

Lista viva: GET /TOKEN/v3/ferramentas
