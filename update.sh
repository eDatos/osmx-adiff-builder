#!/bin/bash
# Adaptado de osmx-adiff-builder/update.sh (CC0). Cambios para Custom-OSM:
#  - Listado de secuencias SIN osm-cli: osm-cli (0.2.4) requiere ficheros de estado por-secuencia
#    (NNN/NNN/NNN.state.txt) que osmdbt no genera (solo el state.txt raíz) -> panica. Lo sustituimos
#    por un bucle trivial que lee el state.txt raíz y enumera, como sugiere el propio informe.
#  - nullglob + manejo de errores para minutos sin cambios.
# Uso: update.sh <planet.osmx>
set -uo pipefail
shopt -s nullglob

DB="$1"
REPL_URL="${REPLICATION_URL:?REPLICATION_URL no definido}"
STAGE="${STAGE_DIR:-/mnt/osmcha}"
cd /tmp

# Secuencia/tiempo actuales del feed (state.txt raíz, formato osmdbt: sequenceNumber= / timestamp=)
state=$(curl -sf "$REPL_URL/state.txt") || { echo "[update] no se pudo leer $REPL_URL/state.txt"; exit 0; }
cur=$(printf '%s\n' "$state" | sed -n 's/^sequenceNumber=//p' | tr -d '[:space:]')
ts=$(printf '%s\n' "$state"  | sed -n 's/^timestamp=//p'      | tr -d '[:space:]' | tr -d '\\')
from=$(( $(osmx query "$DB" seqnum) + 1 ))

[ -z "$cur" ] && { echo "[update] state.txt sin sequenceNumber"; exit 0; }

seqno="$from"
while [ "$seqno" -le "$cur" ]; do
  p=$(printf "%09d" "$seqno")
  url="$REPL_URL/${p:0:3}/${p:3:3}/${p:6:3}.osc.gz"

  if ! curl -sfL "$url" | gzip -d > "$seqno.osc"; then
    echo "[update] sin/.osc para seq $seqno ($url), salto"; rm -f "$seqno.osc"; seqno=$((seqno+1)); continue
  fi

  tmpdir=$(mktemp -d)
  if osmx-rs augmented-diff --split "$DB" "$seqno.osc" "$tmpdir"; then
    for file in "$tmpdir"/*.adiff; do
      changeset=$(basename -s .adiff "$file")
      mkdir -p "$STAGE/stage-data/split-adiffs/$changeset/"
      mv "$file" "$STAGE/stage-data/split-adiffs/$changeset/$seqno.adiff"
    done
  else
    echo "[update] augmented-diff fallo en seq $seqno"
  fi
  rm -rf "$tmpdir"

  # Avanza el espejo OSMExpress (imprescindible para el siguiente diff)
  osmx update "$DB" "$seqno.osc" "$seqno" "$ts" --commit
  rm -f "$seqno.osc"
  seqno=$((seqno+1))
done
