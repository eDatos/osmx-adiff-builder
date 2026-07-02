#!/bin/bash
# EDATOS-5784: adapted from osmx-adiff-builder/update.sh (CC0). Changes:
#  - Sequence listing WITHOUT osm-cli: osm-cli (0.2.4) requires per-sequence state files
#    (NNN/NNN/NNN.state.txt) that osmdbt does not generate (only the root state.txt) -> it panics.
#    We replace it with a trivial loop that reads the root state.txt and enumerates, as the report suggests.
#  - nullglob + error handling for minutes with no changes.
# Usage: update.sh <planet.osmx>
set -uo pipefail
shopt -s nullglob

DB="$1"
REPL_URL="${REPLICATION_URL:?REPLICATION_URL not set}"
STAGE="${STAGE_DIR:-/mnt/osmcha}"
cd /tmp

# EDATOS-5784: current sequence/time of the feed (root state.txt, osmdbt format: sequenceNumber= / timestamp=)
state=$(curl -sf "$REPL_URL/state.txt") || { echo "[update] could not read $REPL_URL/state.txt"; exit 0; }
cur=$(printf '%s\n' "$state" | sed -n 's/^sequenceNumber=//p' | tr -d '[:space:]')
ts=$(printf '%s\n' "$state"  | sed -n 's/^timestamp=//p'      | tr -d '[:space:]' | tr -d '\\')
from=$(( $(osmx query "$DB" seqnum) + 1 ))

[ -z "$cur" ] && { echo "[update] state.txt without sequenceNumber"; exit 0; }

seqno="$from"
while [ "$seqno" -le "$cur" ]; do
  p=$(printf "%09d" "$seqno")
  url="$REPL_URL/${p:0:3}/${p:3:3}/${p:6:3}.osc.gz"

  if ! curl -sfL "$url" | gzip -d > "$seqno.osc"; then
    echo "[update] no .osc for seq $seqno ($url), skipping"; rm -f "$seqno.osc"; seqno=$((seqno+1)); continue
  fi

  tmpdir=$(mktemp -d)
  if osmx-rs augmented-diff --split "$DB" "$seqno.osc" "$tmpdir"; then
    for file in "$tmpdir"/*.adiff; do
      changeset=$(basename -s .adiff "$file")
      mkdir -p "$STAGE/stage-data/split-adiffs/$changeset/"
      mv "$file" "$STAGE/stage-data/split-adiffs/$changeset/$seqno.adiff"
    done
  else
    echo "[update] augmented-diff failed on seq $seqno"
  fi
  rm -rf "$tmpdir"

  # EDATOS-5784: advance the OSMExpress mirror (required for the next diff)
  osmx update "$DB" "$seqno.osc" "$seqno" "$ts" --commit
  rm -f "$seqno.osc"
  seqno=$((seqno+1))
done
