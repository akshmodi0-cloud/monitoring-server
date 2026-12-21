# Monitoring two devices on the same WiFi

Goal: from **this Windows PC** monitor both:

| Device | Found IP | Exporter | Port |
|---|---|---|---|
| This Windows PC | `10.80.80.68` | `windows_exporter` (Apache-2.0, free) | 9182 |
| Rishi's MacBook Air | `10.80.80.6` (verify!) | `node_exporter` darwin (Apache-2.0, free) | 9100 |

The IPs were found from the local ARP table. Verify the Mac's real IP on the Mac:
```bash
ipconfig getifaddr en0      # Wi-Fi interface (en0 on most Macs)
```
If it is different, edit `config/prometheus/targets/devices.yml` and replace
`10.80.80.6` with the real IP. Prometheus picks up the change in 30 seconds.

---

## 1. On this Windows PC (already done in the demo)

Download the free exporter (v0.32.2) and run it:

```powershell
Invoke-WebRequest -Uri 'https://github.com/prometheus-community/windows_exporter/releases/download/v0.32.2/windows_exporter-0.32.2-amd64.exe' -OutFile windows_exporter.exe
.\windows_exporter.exe --web.listen-address=:9182 --collectors.enabled=cpu,memory,logical_disk,net,os,system,service
```

Check: `http://127.0.0.1:9182/metrics`

Metric names on Windows are different: `windows_cpu_time_seconds_total`,
`windows_memory_available_bytes`, `windows_memory_physical_total_bytes`.
Dashboard **06 - Instances Overview** has Windows panels for these.

---

## 2. On Rishi's MacBook Air

### Fastest way — one script
Open Terminal on the Mac and paste these three lines:

```bash
curl -LO https://raw.githubusercontent.com/akshmodi0-cloud/monitoring-server/main/scripts/start-node-exporter-mac.command
chmod +x start-node-exporter-mac.command
./start-node-exporter-mac.command
```

It detects Intel vs Apple Silicon, downloads the free exporter, prints the
Mac's Wi-Fi IP, and starts the exporter on port 9100. Click **Allow** if macOS
asks about incoming connections. Keep the Terminal window open.

### Manual way (same result)

### Step 1 — find the chip type
```bash
uname -m
```
- `arm64` → Apple Silicon (M1/M2/M3…)
- `x86_64` → Intel Mac

### Step 2 — download the free node_exporter for macOS
Apple Silicon:
```bash
curl -LO https://github.com/prometheus/node_exporter/releases/download/v1.8.1/node_exporter-1.8.1.darwin-arm64.tar.gz
tar xzf node_exporter-1.8.1.darwin-arm64.tar.gz
cd node_exporter-1.8.1.darwin-arm64
```

Intel Mac:
```bash
curl -LO https://github.com/prometheus/node_exporter/releases/download/v1.8.1/node_exporter-1.8.1.darwin-amd64.tar.gz
tar xzf node_exporter-1.8.1.darwin-amd64.tar.gz
cd node_exporter-1.8.1.darwin-amd64
```

### Step 3 — start it
```bash
./node_exporter --web.listen-address=:9100
```
Keep this Terminal window open. Check on the Mac:
```bash
curl localhost:9100/metrics | head
```

### Step 4 — allow incoming connections on the Mac
If macOS asks to allow incoming connections, click **Allow**.
If blocked: System Settings → Network → Firewall → options → allow `node_exporter`
(or temporarily turn the firewall off for the test).

### Step 5 — verify from this Windows PC
```powershell
curl http://10.80.80.6:9100/metrics
```
Then in Prometheus → Status → Targets, `rishi-macbook-air` must be **UP**.

### Optional — keep it running after Terminal closes
Create `~/Library/LaunchAgents/io.prometheus.node_exporter.plist` and load it:
```bash
launchctl load ~/Library/LaunchAgents/io.prometheus.node_exporter.plist
```

---

## 3. See it in Grafana

Open: `http://127.0.0.1:3000/d/instances-overview`

The UP table shows both devices:
- `this-windows-pc` (UP when windows_exporter runs)
- `rishi-macbook-air` (UP when node_exporter runs on the Mac)

CPU / RAM / disk panels:
- Mac uses `node_*` metrics (same as Linux servers)
- Windows uses `windows_*` metrics (separate panels)

If the Mac is DOWN, the `ServerDown` alert fires after 1 minute — that is the
proof that monitoring works across the WiFi.

---

## Notes

- The two devices must be on the same WiFi subnet (`10.80.80.x` here).
- If DHCP changes the Mac's IP, use its Bonjour name `rishi-macbook-air.local`
  in `devices.yml` (works if Bonjour/mDNS is available on the monitoring host).
- Both tools are free open source: `node_exporter` and `windows_exporter` are Apache-2.0.
