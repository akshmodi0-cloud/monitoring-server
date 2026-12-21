#!/bin/bash
# =============================================================================
# start-node-exporter-mac.command - run this ON RISHI'S MACBOOK AIR.
#
# WHY: it downloads the FREE node_exporter for macOS (Apache-2.0) and starts
#      it on port 9100, so our Prometheus server can scrape it over the WiFi.
#
# HOW TO RUN:
#   1. Open Terminal on the Mac.
#   2. Paste:
#      curl -LO https://raw.githubusercontent.com/akshmodi0-cloud/monitoring-server/main/scripts/start-node-exporter-mac.command
#      chmod +x start-node-exporter-mac.command
#      ./start-node-exporter-mac.command
#   3. When macOS asks "Allow incoming connections?" click ALLOW.
#   4. Keep the Terminal window open. Closing it stops the exporter.
#
# Optional auto-start after reboot: see docs/MULTI-DEVICE.md
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")"

VERSION="1.8.1"
ARCH="$(uname -m)"

case "$ARCH" in
  arm64)  FILE="node_exporter-${VERSION}.darwin-arm64.tar.gz" ;;
  x86_64) FILE="node_exporter-${VERSION}.darwin-amd64.tar.gz" ;;
  *) echo "ERROR: unsupported CPU architecture: $ARCH"; exit 1 ;;
esac

echo "Detected architecture: $ARCH"
echo "File: $FILE"

# Show the Wi-Fi IP so you can confirm it matches config/prometheus/targets/devices.yml
IP="$(ipconfig getifaddr en0 || true)"
echo "Mac Wi-Fi IP (en0): ${IP:-not found - check System Settings > Network}"

if [ ! -x ./node_exporter ]; then
  echo "Downloading node_exporter (free, Apache-2.0)..."
  curl -fLO "https://github.com/prometheus/node_exporter/releases/download/v${VERSION}/${FILE}"
  echo "Extracting..."
  tar xzf "$FILE"
  DIR="$(find . -maxdepth 1 -type d -name "node_exporter-${VERSION}.darwin-*" | head -1)"
  cp "$DIR/node_exporter" ./node_exporter
  chmod +x ./node_exporter
else
  echo "node_exporter already present - starting it."
fi

echo
echo "Starting node_exporter on :9100 ..."
echo "Verify on this Mac:  curl localhost:9100/metrics | head"
echo "Verify from Windows: curl http://${IP:-10.80.80.41}:9100/metrics"
echo "Press Ctrl+C to stop."
echo
# Disable the thermal collector: macOS does not expose CPU power status and
# it only produces a harmless error in the log.
./node_exporter --web.listen-address=:9100 --no-collector.thermal
