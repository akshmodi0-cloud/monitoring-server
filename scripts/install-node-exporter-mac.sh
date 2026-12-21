#!/bin/bash
# =============================================================================
# install-node-exporter-mac.sh - run this ON RISHI'S MACBOOK AIR.
#
# WHY: it installs node_exporter as a macOS launchd service:
#      - starts automatically after login / reboot
#      - restarts itself if it crashes
#      - keeps running after you close Terminal
#      So the Mac stays "UP" in our monitoring as long as the device is on.
#
# RUN ON THE MAC:
#   curl -LO https://raw.githubusercontent.com/akshmodi0-cloud/monitoring-server/main/scripts/install-node-exporter-mac.sh
#   chmod +x install-node-exporter-mac.sh
#   ./install-node-exporter-mac.sh
#
# First stop any node_exporter running manually in Terminal (Ctrl+C), otherwise
# port 9100 is already in use.
#
# License: Apache-2.0 (part of this free project).
# =============================================================================
set -euo pipefail

VERSION="1.8.1"
HOME_DIR="$HOME"
EXE="$HOME_DIR/node_exporter"
PLIST="$HOME_DIR/Library/LaunchAgents/io.prometheus.node_exporter.plist"
LOG="/tmp/node_exporter.log"

ARCH="$(uname -m)"
case "$ARCH" in
  arm64)  FILE="node_exporter-${VERSION}.darwin-arm64.tar.gz" ;;
  x86_64) FILE="node_exporter-${VERSION}.darwin-amd64.tar.gz" ;;
  *) echo "ERROR: unsupported architecture: $ARCH"; exit 1 ;;
esac

# 1. Make sure the binary exists.
if [ ! -x "$EXE" ]; then
  echo "Downloading node_exporter ${VERSION} for ${ARCH}..."
  cd "$HOME_DIR"
  curl -fLO "https://github.com/prometheus/node_exporter/releases/download/v${VERSION}/${FILE}"
  tar xzf "$FILE"
  DIR="$(find "$HOME_DIR" -maxdepth 1 -type d -name "node_exporter-${VERSION}.darwin-*" | head -1)"
  cp "$DIR/node_exporter" "$EXE"
  chmod +x "$EXE"
fi

# 2. Stop any manual instance so launchd can own port 9100.
pkill -f "$EXE" 2>/dev/null || true
sleep 1

# 3. Write the launchd service definition.
mkdir -p "$HOME_DIR/Library/LaunchAgents"
cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>io.prometheus.node_exporter</string>
  <key>ProgramArguments</key>
  <array>
    <string>$EXE</string>
    <string>--web.listen-address=:9100</string>
    <string>--no-collector.thermal</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <true/>
  <key>StandardOutPath</key>
  <string>$LOG</string>
  <key>StandardErrorPath</key>
  <string>$LOG</string>
</dict>
</plist>
EOF
echo "Wrote $PLIST"

# 4. Load it now.
launchctl unload "$PLIST" 2>/dev/null || true
launchctl load "$PLIST"
echo "Service loaded. Checking..."

sleep 2
if curl -s http://localhost:9100/metrics | head -1 >/dev/null; then
  echo "SUCCESS: node_exporter is running as a service on :9100"
  echo "Mac WiFi IP: $(ipconfig getifaddr en0 || echo unknown)"
  echo "Logs: $LOG"
else
  echo "FAILED - inspect the log: cat $LOG"
  exit 1
fi

echo
echo "It will now restart automatically after reboot or crash."
echo "To stop it: launchctl unload $PLIST"
