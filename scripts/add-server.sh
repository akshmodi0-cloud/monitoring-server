#!/usr/bin/env bash
# =============================================================================
# add-server.sh - add a new server to monitoring in ONE command.
#
# WHY: you have 1 S3 + 1 production server now, and will add more later.
#      This script does everything so you never forget a step:
#        1. adds the server to Ansible inventory
#        2. installs node_exporter there (via Ansible)
#        3. writes a Prometheus target file
#      Prometheus auto-detects the new file within 30 seconds - NO RESTART.
#
# USE:
#   bash scripts/add-server.sh prod-2 10.0.0.13 server production
#   bash scripts/add-server.sh s3-2   10.0.0.14 server s3-storage
#
# ARGUMENTS: name, ip, role (server/proxy/database), function (plain text)
# =============================================================================
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

if [ "$#" -lt 3 ]; then
  echo "Usage: bash scripts/add-server.sh <name> <ip> <role> [function]"
  echo "Example: bash scripts/add-server.sh prod-2 10.0.0.13 server production"
  exit 1
fi

NAME="$1"
IP="$2"
ROLE="$3"
FUNC="${4:-server}"

# Reject unsafe characters (these become file names and YAML labels).
if ! [[ "$NAME" =~ ^[a-zA-Z0-9_-]+$ ]]; then
  echo "ERROR: name may only contain letters, numbers, - and _"
  exit 1
fi
if ! [[ "$IP" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "ERROR: IP must look like 10.0.0.13"
  exit 1
fi

TARGET_FILE="$ROOT/config/prometheus/targets/auto/${NAME}.yml"
INVENTORY="$ROOT/ansible/inventory.ini"

if [ -f "$TARGET_FILE" ] || grep -q "^${NAME}[[:space:]]" "$INVENTORY"; then
  echo "ERROR: server '$NAME' is already monitored. Nothing changed."
  exit 1
fi

# 1. Prometheus target file - this is what makes monitoring automatic.
cat > "$TARGET_FILE" <<EOF
# Auto-created by scripts/add-server.sh on \$(date +%F).
# Prometheus reloads this file every 30s. Delete it to stop monitoring.
- targets: ["${IP}:9100"]
  labels:
    instance_name: ${NAME}
    role: ${ROLE}
    function: ${FUNC}
EOF
echo "[1/3] Created Prometheus target: $TARGET_FILE"

# 2. Add to Ansible inventory under [servers].
# (insert before the [monitoring] section)
python3 - "$INVENTORY" "$NAME" "$IP" <<'PY'
import sys
path, name, ip = sys.argv[1], sys.argv[2], sys.argv[3]
with open(path, encoding="utf-8") as f:
    text = f.read()
line = f"{name}     ansible_host={ip}\n"
if "[monitoring]" in text:
    text = text.replace("[monitoring]", line + "\n[monitoring]", 1)
else:
    text += "\n[servers]\n" + line
with open(path, "w", encoding="utf-8") as f:
    f.write(text)
PY
echo "[2/3] Added $NAME to Ansible inventory"

# 3. Install node_exporter on the new server (only if reachable).
echo "[3/3] Installing node_exporter on $NAME ..."
if ansible-playbook -i "$INVENTORY" "$ROOT/ansible/site.yml" --limit "$NAME" -K; then
  echo
  echo "DONE. Prometheus will start scraping $NAME ($IP:9100) within 30 seconds."
  echo "No Prometheus restart is needed. Check: https://prometheus.lan/targets"
else
  echo
  echo "WARNING: Ansible could not reach $NAME. The target file is already in place,"
  echo "so Prometheus will show it as DOWN until node_exporter is installed."
fi
