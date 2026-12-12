#!/usr/bin/env bash
# =============================================================================
# secrets-from-openbao.sh - fetch secrets at deploy time, never from Git.
# WHY: Git history is forever. Passwords belong in OpenBao (MPL-2.0, free).
#HOW:
#   bao kv put secret/monitoring \
#       grafana_admin_password=... smtp_password=... woodpecker_agent_secret=...
#   BAO_TOKEN=<your-token> bash scripts/secrets-from-openbao.sh
#   set -a; . ./.env.secrets; set +a     # load into the shell / CI job
# The BAO_TOKEN itself must come from your CI secret store, NOT this repo.
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."

: "${BAO_TOKEN:?set BAO_TOKEN in your environment or CI secret store}"
export BAO_ADDR="${BAO_ADDR:-https://bao.lan:8200}"
export BAO_TOKEN

# 1. write non-file secrets into a git-ignored env file
{
  echo "GRAFANA_ADMIN_PASSWORD=$(bao kv get -field=grafana_admin_password secret/monitoring)"
  echo "WOODPECKER_AGENT_SECRET=$(bao kv get -field=woodpecker_agent_secret secret/monitoring)"
} > .env.secrets
chmod 600 .env.secrets

# 2. Alertmanager needs the SMTP password as a FILE
bao kv get -field=smtp_password secret/monitoring > secrets/smtp_password
chmod 600 secrets/smtp_password

echo "Secrets loaded into .env.secrets and secrets/smtp_password (both git-ignored)."
echo "In CI: 'set -a; . ./.env.secrets; set +a' before 'docker compose up -d'."
