#!/bin/bash
# EDATOS-5784: adiff-builder loop — waits for the .osmx seed, then every 60s runs update.sh (generates split
# adiffs and advances the .osmx) + merge.mk (merges into bucket-data/changesets/<id>.adiff). flock
# prevents overlaps. The bucket-data/ output is served by adiff-web (nginx) on :8083.
set -uo pipefail

DB="${OSMX_DB:-/mnt/osmx/planet.osmx}"
STAGE="${STAGE_DIR:-/mnt/osmcha}"
export STAGE_DIR="$STAGE"
export REPLICATION_URL="${REPLICATION_URL:?REPLICATION_URL not set}"

mkdir -p "$STAGE/stage-data/split-adiffs" "$STAGE/stage-data/changesets" "$STAGE/bucket-data/changesets"

echo "[adiff] waiting for OSMExpress seed at $DB ..."
while [ ! -f "$DB" ]; do sleep 5; done
echo "[adiff] seed ready (seqnum=$(osmx query "$DB" seqnum 2>/dev/null)). REPLICATION_URL=$REPLICATION_URL"

while true; do
  (
    flock -n 9 || { echo "[adiff] previous cycle still running, skipping"; exit 0; }
    bash /opt/adiff/update.sh "$DB" 2>&1 | tail -8
    make -s -C "$STAGE" -f /opt/adiff/merge.mk 2>&1 | tail -8
  ) 9>/tmp/adiff.lock
  sleep 60
done
