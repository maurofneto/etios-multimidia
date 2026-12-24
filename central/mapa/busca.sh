#!/bin/bash
# espera a montagem de rotas/mapa terminar e então gera o índice de busca (prioridade baixa)
cd ~/opt/mapa
while pgrep -f montar.sh >/dev/null; do sleep 30; done
echo "== busca $(date)"
docker run --rm --network none --cpus 1 --cpu-shares 256 --memory 4g --user $(id -u):$(id -g) -v $PWD:/m mapa-tools:1 python3 /m/busca/gera.py /m/dados/sp.osm.pbf /m/busca/sp-busca.db
echo "== fim busca $(date)"
