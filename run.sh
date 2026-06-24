#!/bin/bash
# Bucle del adiff-builder: espera la semilla .osmx, y cada 60s ejecuta update.sh (genera split
# adiffs y avanza la .osmx) + merge.mk (fusiona a bucket-data/changesets/<id>.adiff). flock evita
# solapamientos. La salida bucket-data/ la sirve adiff-web (nginx) en :8083.
set -uo pipefail

DB="${OSMX_DB:-/mnt/osmx/planet.osmx}"
STAGE="${STAGE_DIR:-/mnt/osmcha}"
export STAGE_DIR="$STAGE"
export REPLICATION_URL="${REPLICATION_URL:?REPLICATION_URL no definido}"

mkdir -p "$STAGE/stage-data/split-adiffs" "$STAGE/stage-data/changesets" "$STAGE/bucket-data/changesets"

echo "[adiff] esperando semilla OSMExpress en $DB ..."
while [ ! -f "$DB" ]; do sleep 5; done
echo "[adiff] semilla lista (seqnum=$(osmx query "$DB" seqnum 2>/dev/null)). REPLICATION_URL=$REPLICATION_URL"

while true; do
  (
    flock -n 9 || { echo "[adiff] ciclo anterior aún en curso, salto"; exit 0; }
    bash /opt/adiff/update.sh "$DB" 2>&1 | tail -8
    make -s -C "$STAGE" -f /opt/adiff/merge.mk 2>&1 | tail -8
  ) 9>/tmp/adiff.lock
  sleep 60
done
