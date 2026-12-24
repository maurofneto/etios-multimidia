#!/bin/bash
# Mapas do carro sob demanda: lê a última atividade marcada pelo carro-receptor e decide ligar/desligar
# mapa-tiles e mapa-rotas (por NOME de container). MODO=ativo (padrão desde 23/12) liga e desliga; MODO=anotar só registra.
# Para desfazer: remover as linhas "ocioso.sh" do crontab e rodar: docker start mapa-tiles mapa-rotas
MODO="${MODO:-ativo}"; OCIOSO="${OCIOSO:-1200}"; LOG="$HOME/opt/mapa/ocioso.log"
exec 9>/tmp/mapa-ocioso.lock; flock -n 9 || exit 0
anterior=""
while true; do
  j=$(docker exec carro-receptor cat /data/mapa-uso.json 2>/dev/null)
  t=$(echo "$j" | grep -oP "\"t\": *\K[0-9]+"); t=${t:-0}
  m=$(echo "$j" | grep -oP "\"motivo\": *\"\K[a-z]+")
  agora=$(date +%s); parado=$((agora-t)); rodando=0
  for c in mapa-tiles mapa-rotas; do [ "$(docker inspect -f "{{.State.Running}}" $c 2>/dev/null)" = true ] && rodando=$((rodando+1)); done
  if [ $parado -lt $OCIOSO ] && [ $rodando -lt 2 ]; then acao=ligar
  elif [ $parado -ge $OCIOSO ] && [ $rodando -gt 0 ]; then acao=desligar
  else acao=manter; fi
  if [ "$MODO" = ativo ]; then
    if [ $acao = ligar ]; then docker start mapa-tiles mapa-rotas >/dev/null 2>&1; fi
    if [ $acao = desligar ]; then docker stop mapa-tiles mapa-rotas >/dev/null 2>&1; fi
  fi
  estado="$acao $([ $parado -lt $OCIOSO ] && echo em_uso || echo ocioso)"
  if [ "$estado" != "$anterior" ]; then
    echo "$(date "+%F %T") [$MODO] $([ $MODO = anotar ] && echo "faria: ")$acao · último uso há ${parado}s (${m:-nenhum}) · mapas ligados: $rodando/2" >> "$LOG"
    anterior="$estado"
    [ $(stat -c%s "$LOG") -gt 1000000 ] && tail -n 2000 "$LOG" > "$LOG.tmp" && mv "$LOG.tmp" "$LOG"
  fi
  sleep 5
done
