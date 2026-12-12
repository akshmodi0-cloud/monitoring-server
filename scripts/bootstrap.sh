#!/usr/bin/env bash
# =============================================================================
# bootstrap.sh - first-time setup on the Linux monitoring host.
# WHY: generates all local files that must NOT be committed (env, keys,
#      password hash). Safe to re-run: it never overwrites existing files.
# Run:  bash scripts/bootstrap.sh
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."

# 1. local env files (git-ignored)
[ -f .env ]      || cp .env.example .env
[ -f ci/.env ]   || cp ci/.env.example ci/.env
[ -f secrets/smtp_password ] || cp secrets/smtp_password.example secrets/smtp_password

# 2. folders for TLS + basic auth
mkdir -p config/nginx/certs config/nginx/auth config/nginx/conf.d

# 3. self-signed certificate valid for all three hostnames.
#    For a public site use a free Let's Encrypt certificate instead (also free).
if [ ! -f config/nginx/certs/server.crt ]; then
  echo "Generating a self-signed TLS certificate..."
  openssl req -x509 -nodes -days 365 -newkey rsa:2048 \
    -keyout config/nginx/certs/server.key \
    -out config/nginx/certs/server.crt \
    -subj "/CN=grafana.lan" \
    -addext "subjectAltName=DNS:grafana.lan,DNS:prometheus.lan,DNS:alertmanager.lan"
fi

# 4. htpasswd file for basic auth (bcrypt = -B)
if [ ! -f config/nginx/auth/htpasswd ]; then
  echo "Creating the basic-auth user 'admin'..."
  if command -v htpasswd >/dev/null 2>&1; then
    htpasswd -Bc config/nginx/auth/htpasswd admin
  else
    echo "Using a container to generate the hash (htpasswd not installed)..."
    docker run --rm --entrypoint htpasswd httpd:2 -Bbn admin > config/nginx/auth/htpasswd
  fi
fi

# 5. permissions: the TLS key and SMTP password are readable only by owner
chmod 600 config/nginx/certs/server.key secrets/smtp_password
chmod 644 config/nginx/auth/htpasswd   # hash only, not a plaintext password

echo
echo "DONE. Now EDIT these files before starting:"
echo "  1. .env                               (set GRAFANA_ADMIN_PASSWORD)"
echo "  2. secrets/smtp_password              (real SMTP password)"
echo "  3. config/alertmanager/alertmanager.yml (SMTP host, from, to)"
echo "  4. ci/.env                            (OAuth client/secret, agent secret)"
echo "  5. ansible/inventory.ini              (real server IPs)"
echo
echo "Then: docker compose up -d"
