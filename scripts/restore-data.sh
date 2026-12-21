#!/usr/bin/env bash
# =============================================================================
# restore-data.sh - restore a backup made by backup-data.sh.
#
# WARNING: this DELETES current data in the volumes before restoring.
# You must type RESTORE to confirm.
#
# RUN:  bash scripts/restore-data.sh backups/2026-12-21-1200
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."

if [ "$#" -ne 1 ]; then
  echo "Usage: bash scripts/restore-data.sh backups/<timestamp>"
  exit 1
fi

SRC="$1"
if [ ! -d "$SRC" ]; then
  echo "ERROR: backup folder not found: $SRC"
  exit 1
fi

echo "This will DELETE the current Prometheus/Grafana/Loki/Alertmanager data."
read -r -p 'Type RESTORE to continue: ' CONFIRM
if [ "$CONFIRM" != "RESTORE" ]; then
  echo "Cancelled."
  exit 1
fi

docker compose down

vol_for() {
  docker volume ls --format '{{.Name}}' | grep -E "${1}$" | head -1 || true
}

for pair in "prometheus_data" "grafana_data" "loki_data" "alertmanager_data" "promtail_positions"; do
  TAR="$SRC/$pair.tar.gz"
  [ -f "$TAR" ] || continue
  VOL="$(vol_for "$pair")"
  if [ -z "$VOL" ]; then
    echo "  volume for $pair missing - skipped"
    continue
  fi
  echo "  restoring $VOL from $TAR"
  docker run --rm -v "$VOL:/data" -v "$SRC:/backup:ro" alpine:3.20 \
    sh -c "rm -rf /data/* && tar xzf /backup/$pair.tar.gz -C /data"
done

docker compose up -d
echo "DONE. Check: docker compose ps  and  https://grafana.lan"
