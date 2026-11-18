#!/bin/bash
# EDATOS-5784: adiff-builder loop — waits for the .osmx seed, then every 60s runs update.sh (generates split
# adiffs and advances the .osmx) + merge.mk (merges into bucket-data/changesets/<id>.adiff). flock
# prevents overlaps. The bucket-data/ output is served by adiff-web (nginx) on :8083.
set -uo pipefail

DB="${OSMX_DB:-/mnt/osmx/planet.osmx}"
STAGE="${STAGE_DIR:-/mnt/osmcha}"
export STAGE_DIR="$STAGE"
export REPLICATION_URL="${REPLICATION_URL:?REPLICATION_URL not set}"
HEARTBEAT=/tmp/adiff.heartbeat
GC_EVERY_SECONDS="${GC_EVERY_SECONDS:-3600}"

mkdir -p "$STAGE/stage-data/split-adiffs" "$STAGE/stage-data/changesets" "$STAGE/bucket-data/changesets"

# EDATOS-5941: keep the heartbeat fresh during a seed step (a big expand outlasts the healthcheck's limit).
# Not for the loop's cycle: a hung update.sh must still go stale.
with_heartbeat() {
  local hb rc
  ( while :; do touch "$HEARTBEAT"; sleep 10; done ) &
  hb=$!
  "$@"; rc=$?
  kill "$hb" 2>/dev/null
  return "$rc"
}

# EDATOS-5941: adiff-builder's half of the Swarm seed: expand the dump replication-job hands over in
# seed.osm.pbf(.done) and pin its sequenceNumber. Locally bootstrap-adiff.sh does it. See CLAUDE.md.
seed_from_dump() {
  local dir seed seq
  dir="$(dirname "$DB")"; seed="$dir/seed.osm.pbf"
  [ -f "$DB.done" ] && return 0
  echo "[adiff] waiting for replication-job's dump ($seed.done) ..."
  until [ -f "$seed.done" ]; do touch "$HEARTBEAT"; sleep 10; done
  seq="$(sed -n 's/^sequenceNumber=//p' "$seed.done")"
  # A planet.osmx without .done is a partial expand: start over.
  rm -f "$DB" "$DB-lock"
  with_heartbeat osmx expand "$seed" "$DB" || return 1
  printf '<osmChange version="0.6"></osmChange>' > "$dir/empty.osc"
  with_heartbeat osmx update "$DB" "$dir/empty.osc" "$seq" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --commit || return 1
  echo "sequenceNumber=$seq" > "$DB.done"
  rm -f "$seed" "$seed.done" "$dir/empty.osc"
  echo "[adiff] seeded $DB at sequenceNumber=$seq"
}

if [ "${ADIFF_SEED:-false}" = "true" ]; then
  seed_from_dump || { echo "[adiff] ERROR: seed failed" >&2; exit 1; }
fi

echo "[adiff] waiting for OSMExpress seed at $DB ..."
while [ ! -f "$DB" ]; do touch "$HEARTBEAT"; sleep 5; done
echo "[adiff] seed ready (seqnum=$(osmx query "$DB" seqnum 2>/dev/null)). REPLICATION_URL=$REPLICATION_URL"

last_gc=0
while true; do
  # EDATOS-5941: liveness of this loop for the Swarm healthcheck (no HTTP server here).
  touch "$HEARTBEAT"
  (
    flock -n 9 || { echo "[adiff] previous cycle still running, skipping"; exit 0; }
    bash /opt/adiff/update.sh "$DB" 2>&1 | tail -8
    make -s -C "$STAGE" -f /opt/adiff/merge.mk 2>&1 | tail -8
    # EDATOS-5941: retention of the split adiffs of closed changesets (they grew without limit).
    if [ $(( $(date +%s) - last_gc )) -ge "$GC_EVERY_SECONDS" ]; then
      (cd "$STAGE" && sh /opt/adiff/gc.sh 2>&1 | tail -3)
    fi
  ) 9>/tmp/adiff.lock
  [ $(( $(date +%s) - last_gc )) -ge "$GC_EVERY_SECONDS" ] && last_gc=$(date +%s)
  sleep 60
done
