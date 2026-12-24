#!/bin/bash
# Monta mapa (planetiler) e rotas (OSRM) de SP com prioridade baixa. Dados regeneráveis.
set -e
cd ~/opt/mapa
U="--user $(id -u):$(id -g)"
echo "== rotas $(date)"
cp dados/sp.osm.pbf rotas/sp.osm.pbf
docker run --rm --network none --cpus 2 --cpu-shares 256 --memory 6g $U -v $PWD/rotas:/data ghcr.io/project-osrm/osrm-backend:v5.27.1 osrm-extract -p /opt/car.lua /data/sp.osm.pbf
docker run --rm --network none --cpus 2 --cpu-shares 256 --memory 6g $U -v $PWD/rotas:/data ghcr.io/project-osrm/osrm-backend:v5.27.1 osrm-partition /data/sp.osrm
docker run --rm --network none --cpus 2 --cpu-shares 256 --memory 6g $U -v $PWD/rotas:/data ghcr.io/project-osrm/osrm-backend:v5.27.1 osrm-customize /data/sp.osrm
rm -f rotas/sp.osm.pbf
echo "== mapa $(date)"
docker run --rm --cpus 2 --cpu-shares 256 --memory 5g -e JAVA_TOOL_OPTIONS=-Xmx3g $U -v $PWD/tiles:/data -v $PWD/dados/sp.osm.pbf:/data/sp.osm.pbf:ro ghcr.io/onthegomap/planetiler:latest --download --osm-path=/data/sp.osm.pbf --output=/data/sp.mbtiles --force --maxzoom=14
echo "== fim $(date)"
