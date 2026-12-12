#!/usr/bin/env bash
# =============================================================================
# test-alert.sh - prove the monitoring actually alerts.
# WHY: a monitoring system you have never tested is only decoration.
# WHAT: stops node_exporter -> waits -> checks Prometheus AND Alertmanager ->
#       restarts it -> checks the alert cleared.
# Run:  bash scripts/test-alert.sh
# =============================================================================
set -uo pipefail
cd "$(dirname "$0")/.."

PROM="http://127.0.0.1:9090"
AM="http://127.0.0.1:9093"

echo "STEP 1/5  Stopping the local node_exporter (simulates a dead server)..."
docker compose stop node-exporter-local

echo "STEP 2/5  Waiting 100s (15s scrape + 'for: 1m' + margin)..."
sleep 100

echo "STEP 3/5  Checking Prometheus..."
PROM_JSON=$(curl -s "$PROM/api/v1/alerts")
if echo "$PROM_JSON" | grep -q 'ServerDown' && echo "$PROM_JSON" | grep -q '"state":"firing"'; then
  echo "  PASS: Prometheus has a FIRING ServerDown alert."
else
  echo "  FAIL: no firing ServerDown in Prometheus. Check: docker compose logs prometheus"
fi

echo "STEP 4/5  Checking Alertmanager received it..."
AM_JSON=$(curl -s "$AM/api/v2/alerts")
if echo "$AM_JSON" | grep -q 'ServerDown'; then
  echo "  PASS: Alertmanager has the alert (email/ntfy delivery depends on your config)."
else
  echo "  FAIL: Alertmanager has no alert. Check its route config and logs."
fi

echo "STEP 5/5  Restarting node_exporter and waiting 60s for recovery..."
docker compose start node-exporter-local
sleep 60
if ! curl -s "$PROM/api/v1/alerts" | grep -q 'ServerDown'; then
  echo "  PASS: alert cleared after the service came back."
else
  echo "  INFO: alert may still be shown briefly; check the UI after another minute."
fi

echo "Test finished. Review the Alertmanager UI at http://127.0.0.1:9093/#/alerts"
