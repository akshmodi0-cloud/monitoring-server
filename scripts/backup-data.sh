#!/usr/bin/env bash
# =============================================================================
# backup-data.sh - back up ALL monitoring data on the Ubuntu server.
#
# WHY: Docker named volumes survive container restarts, but a disk failure or
#      a bad `docker compose down -v` deletes them. Backups make data recoverable.
#
# RUN:  bash scripts/backup-data.sh
# OUTPUT: backups/monitoring-YYYY-MM-DD-HHMM.tar.gz  + one tar per volume
#
# Tip: run daily with cron:
#   0 2 * * * cd /home/ops/monitoring-server && bash scripts/backup-data.sh
#
# License: Apache-2.0 (part of this free project).
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."

STAMP="$(date +%F-%H%M)"
BACKUP_DIR="$PWD/backups/$STAMP"
mkdir -p "$BACKUP_DIR"
chmod 700 "$BACKUP_DIR"

echo "Backing up to $BACKUP_DIR"

# Find the actual volume name (project prefix can vary with folder name).
vol_for() {
  docker volume ls --format '{{.Name}}' | grep -E "${1}$" | head -1 || true
}

for pair in "prometheus_data" "grafana_data" "loki_data" "alertmanager_data" "promtail_positions"; do
  VOL="$(vol_for "$pair")"
  if [ -z "$VOL" ]; then
    echo "  skip $pair (volume not found)"
    continue
  fi
  echo "  $VOL -> $pair.tar.gz"
  docker run --rm \
    -v "$VOL:/data:ro" \
    -v "$BACKUP_DIR:/backup" \
    alpine:3.20 tar czf "/backup/$pair.tar.gz" -C /data .
done

# Config + secrets contain no metric history but are needed to restore.
echo "  config + .env + secrets"
tar czf "$BACKUP_DIR/config-and-secrets.tar.gz" \
    config .env secrets 2>/dev/null || tar czf "$BACKUP_DIR/config-and-secrets.tar.gz" config

# Keep only the last 14 backups (adjust as you like).
cd "$PWD/backups"
ls -1dt */ 2>/dev/null | tail -n +15 | xargs -r rm -rf

echo "DONE. Backup: $BACKUP_DIR"
echo "Copy it to another disk/host: scp -r $BACKUP_DIR user@other-host:/backups/"
