#!/usr/bin/env bash
# =============================================================================
# setup-linux.sh - ONE command to run the whole monitoring stack on Ubuntu Server.
#
# WHY: a fresher should not have to remember 20 steps. This script does them
#      in order, asks you when real values are needed, and validates the result.
#
# RUN:  cd ~/monitoring-server && bash setup-linux.sh
# SAFE: never overwrites files you already edited (bootstrap.sh uses [ -f ]).
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")"

# Use sudo only when we are not already root.
if [ "$(id -u)" -eq 0 ]; then SUDO=""; else SUDO="sudo"; fi
if [ -n "$SUDO" ] && ! $SUDO -n true 2>/dev/null; then
  echo "This script needs sudo. Enter your password if asked."
fi

echo "============================================================"
echo " STEP 1/8 - Install Docker Engine + Compose and helper tools"
echo "============================================================"
if ! command -v curl >/dev/null 2>&1; then
  $SUDO apt-get update -qq && $SUDO apt-get install -y -qq curl
fi

if ! command -v docker >/dev/null 2>&1; then
  echo "Installing Docker Engine (NOT Docker Desktop)..."
  curl -fsSL https://get.docker.com | $SUDO sh
  $SUDO usermod -aG docker "$USER" || true
  echo "NOTE: log out and back in later to use 'docker' without sudo."
fi

echo "Installing apache2-utils, openssl, python3, ansible..."
$SUDO apt-get update -qq
$SUDO apt-get install -y -qq apache2-utils openssl python3 python3-pip ansible \
  || python3 -m pip install --user ansible || true

# Decide how to call Docker in THIS session (group membership needs re-login).
if docker info >/dev/null 2>&1; then
  DOCKER="docker"
else
  DOCKER="$SUDO docker"
fi

echo "============================================================"
echo " STEP 2/8 - Create local, git-ignored files (safe to re-run)"
echo "============================================================"
bash scripts/bootstrap.sh

echo "============================================================"
echo " STEP 3/8 - Local DNS names for the web UIs (optional)"
echo "============================================================"
read -r -p "Add grafana.lan / prometheus.lan / alertmanager.lan to /etc/hosts? [y/N] " ADDHOSTS
if [[ "$ADDHOSTS" =~ ^[Yy]$ ]]; then
  HOST_IP=$(hostname -I | awk '{print $1}')
  for h in grafana.lan prometheus.lan alertmanager.lan; do
    if ! grep -qw "$h" /etc/hosts 2>/dev/null; then
      echo "$HOST_IP $h" | $SUDO tee -a /etc/hosts >/dev/null
      echo "  added $h -> $HOST_IP"
    fi
  done
fi

echo "============================================================"
echo " STEP 4/8 - Put YOUR values into the placeholder files"
echo "============================================================"
cat <<'EOF'
  .env                                  -> GRAFANA_ADMIN_PASSWORD
  secrets/smtp_password                 -> real SMTP password
  config/alertmanager/alertmanager.yml  -> smtp_smarthost, smtp_from, to:
  ansible/inventory.ini                 -> real server IPs / SSH user
  ci/.env                               -> OAuth client/secret, agent secret (if using CI)
EOF
read -r -p "Edit them now, then press Enter (or type 'skip' to use placeholders): " EDITED

echo "============================================================"
echo " STEP 5/8 - Start the monitoring stack"
echo "============================================================"
$DOCKER compose pull
$DOCKER compose up -d

echo "============================================================"
echo " STEP 6/8 - Validate all configs with the real Prometheus tools"
echo "============================================================"
# Mount the prometheus folder AT /etc/prometheus so rule_files resolves.
$DOCKER run --rm -v "$PWD/config/prometheus:/etc/prometheus" \
  prom/prometheus:v2.53.0 promtool check config /etc/prometheus/prometheus.yml
$DOCKER run --rm -v "$PWD/config:/config" \
  prom/prometheus:v2.53.0 promtool check rules /config/prometheus/rules/alerts.yml
$DOCKER compose exec -T alertmanager amtool check-config /etc/alertmanager/alertmanager.yml

echo "============================================================"
echo " STEP 7/8 - Prove an alert fires (synthetic, takes 1 second)"
echo "============================================================"
$DOCKER run --rm -v "$PWD/config:/config" -v "$PWD/docs:/docs" \
  prom/prometheus:v2.53.0 promtool test rules /docs/demo-alert-test.yml

echo "============================================================"
echo " STEP 8/8 - Optional extras"
echo "============================================================"
read -r -p "Deploy node_exporter to your servers now? [y/N] " DEPLOY
if [[ "$DEPLOY" =~ ^[Yy]$ ]]; then
  (cd ansible && ansible-playbook -i inventory.ini site.yml -K)
fi

read -r -p "Start the Gitea + Woodpecker CI stack too? [y/N] " STARTCI
if [[ "$STARTCI" =~ ^[Yy]$ ]]; then
  $DOCKER compose -f ci/compose.ci.yml --env-file ci/.env up -d
fi

echo
echo "============================================================"
echo " DONE - check status with: $DOCKER compose ps"
echo "============================================================"
$DOCKER compose ps
cat <<'EOF'

Open in your browser:
  https://grafana.lan       (Nginx basic auth: admin, then Grafana admin / GRAFANA_ADMIN_PASSWORD)
  https://prometheus.lan    (Nginx basic auth)
  https://alertmanager.lan  (Nginx basic auth)

Full alert proof (3 minutes, stops a service): bash scripts/test-alert.sh
Troubleshooting: see README.md section 9
EOF
