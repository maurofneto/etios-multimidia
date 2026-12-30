# Histórico de versões do app Bino

O app da central se chamava Etios até a 0.19; a partir da 0.20 se chama Bino. O carro continua sendo um Toyota Etios 2018.

## Painel 8.78 e servidor
- O Bino não diz mais que mudou a rota (ou fez outra coisa) quando nada foi feito: a resposta da IA de conversa que afirmar uma ação é trocada por um aviso.
- "Tenho que ir para", "me mande para", "o endereço certo é" e "estou indo para o endereço errado, ..." agora viram pedido de destino.
- O tanque deixa de ser lido como litros pela IA.
- Busca: o bairro ou a cidade depois do número passa a ser considerado, cada resultado mostra a cidade, e o que não bate é avisado. Pedido do Bino com ponto incerto não inicia sozinho.
- Registro: perguntas e respostas do Bino, busca, rota, destinos, comandos, erros e pedidos lentos ficam 14 dias em disco, visíveis em "Registro" na página de configuração do servidor.

## 0.29
- Só registro, o som não muda: ao falar, ao conferir o som e no "Reiniciar áudio" o app anota o volume máximo da central, qual app de música está tocando e o estado dele. Cada fala da navegação também é anotada, do pedido ao fim. Guarda ainda mudanças de foco, saída de áudio, tempos da voz e falas que o painel decidiu não dizer. Nunca o texto da fala nem o nome da música. Registra também quando o volume, a música ou o player mudam, e a distância da próxima manobra a cada minuto. Eventos no mesmo segundo não se perdem mais.

## 0.28
- Corrige a música que ficava sem volume depois do microfone: a central zera a música enquanto grava, e agora o app lê o volume antes e o repõe ao fechar o microfone.
- Uma fala que termina com o microfone aberto não encerra mais o controle do volume antes da hora.
- 1,5 s e 5 s depois de cada fala o app solta a música de novo e registra o volume. Volume mexido à mão fica como está.
- "Reiniciar áudio" também tira a música do zero.

## 0.27 (29/12/2026)
- O Bino toca no Spotify da central a música pedida pelo nome e volta para o painel.

## 0.20 (24/12/2026)
- O app passa a se chamar Bino: o nome muda na lista de apps e no aviso da central.
- Atualiza por cima, sem perder nada.

## 0.19 (24/12/2026)
- Pergunta ao carro quais dados ele tem e manda a lista ao homelab.
- Passa a ler mais dados do motor em rodízio (acelerador, ar de admissão, pressão do coletor, ajustes de mistura, ignição, temperatura ambiente e outros), sem atrasar rotação e velocidade.

## 0.18 (24/12/2026)
- Corrige a música que ficava baixa e o Bino mudo até fechar o app: o volume sempre volta depois de cada fala.
- Ajustes → Sobre → Áudio: "Reiniciar áudio" e o diagnóstico dos últimos 30 minutos.

## 0.17 (24/12/2026)
- O botão "Atualizar o app" nos Ajustes abre esta página direto no navegador da central.

## 0.16 (24/12/2026)
- Botões dos apps de mídia na aba Mídia: Spotify, Rádio, Música, Bluetooth e vídeos, com o nome e o ícone de cada um.
- Um toque abre o app; vídeo só com o carro parado.

## 0.15 (23/12/2026)
- A voz do Bino e das curvas sai pelo canal de navegação: mais alta e separada da música.

## 0.14 (23/12/2026)
- Botão Falar do Bino: toque para falar, toque de novo para enviar.
- Mapa mais rápido, sem piscar.

## 0.13
- Percebe quando a central está numa ligação.

## 0.12
- Capa da música que está tocando.
- O botão Telefone abre o app de Bluetooth da central quando não há discador.

## 0.11
- Mostra a música que a central está tocando.
- Diagnóstico de mídia e de ligações (só nomes de apps, nunca conteúdo).

## 0.10
- Avisa o painel sobre chamadas recebidas.

## 0.9
- Telefone pelo painel e leitura dos códigos de falha do motor.
- O painel reconhece sozinho o que o app sabe fazer.

## 0.8
- Painel guardado no aparelho: funciona sem internet, com GPS e OBD direto.

## 0.3 a 0.7
- Leitura do OBD pelo Bluetooth, envio ao homelab, reconexão automática e GPS.
