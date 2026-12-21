# What happens when power fails?

## The honest truth

| Situation | Can Prometheus alert? |
|---|---|
| S3 server loses power, monitoring server is up | **Yes** — `ServerDown` fires after 1 minute |
| Production server loses power, monitoring is up | **Yes** — `ServerDown` fires |
| Switch/router loses power, monitoring is up | No network path — you lose sight of the servers |
| **All servers including the monitoring server lose power** | **No.** Nothing is running to send an alert |

A monitoring system cannot report its own death. For that you need something
outside the affected power domain, and you need UPS protection.

---

## 1. Protect the monitoring server with a UPS (most important)

Connect a UPS to the monitoring server by USB. Install free **NUT**
(Network UPS Tools, GPL-2.0):

```bash
sudo apt install nut nut-client
# configure /etc/nut/ups.conf with your UPS driver, then:
sudo systemctl restart nut-server nut-monitor
upsc myups@localhost        # see battery state and runtime
```

Why:
- When mains power fails, the UPS keeps Prometheus/Grafana/Alertmanager alive.
- NUT can report `ups.status = OB` (on battery) and `battery.runtime`.
- Before the battery dies, NUT can **gracefully shut down** the servers in order
  (prod first, S3 later), so data is not corrupted.

Also put the **switch and router on the same UPS** — otherwise the network
path disappears even though the monitoring server is alive.

### Optional: NUT exporter for Grafana
A small free NUT exporter can expose `ups_load`, `battery_runtime`,
`ups_on_battery` to Prometheus. Then add two rules:
- `UPSOnBattery` — power failed, runtime is counting down
- `UPSLowRuntime` — less than 5 minutes left; shut down now

(These rules are not in `alerts.yml` by default — add them only after NUT exists.)

---

## 2. Add an independent watchdog (dead man's switch)

A UPS has limited runtime. For a long outage, put a tiny second monitor on
**different power** — for example a Raspberry Pi or old mini-PC in another
room/building with its own internet connection, or a VM at another office.

It only does one job: every minute it checks
```
https://prometheus.lan/-/healthy
```
If that check fails for 10 minutes, it raises an alert by email/ntfy from its
own SMTP relay. Cost: one cheap device, no paid software. Tools: free
`blackbox_exporter` (Apache-2.0) or a 10-line shell/curl script.

This is the only way to know that "monitoring itself is dead".

---

## 3. Come back automatically after power returns

Set BIOS/UEFI **AC Recovery = Power On** on every server. Then:

- `node_exporter` systemd service has `enabled: true` → starts on boot.
- Docker containers use `restart: unless-stopped` → start on boot.
- Prometheus keeps its history on the named volume `prometheus_data`, so when
  it comes back you can see exactly when each server disappeared.

Check after an outage:
```bash
docker compose ps                 # 7 containers Up
curl http://127.0.0.1:9090/-/healthy
# Grafana -> 06 Instances Overview: all rows UP again
```

---

## 4. Practical priority list

1. **UPS on monitoring server + switch + router** — highest value, lowest cost.
2. **NUT graceful shutdown** — prevents corrupted data on sudden shutdown.
3. **Independent watchdog** at another power source — tells you monitoring died.
4. **BIOS auto power-on + restart policies** — everything comes back by itself.
5. **Test once a quarter**: unplug the UPS input and watch the alerts and shutdown sequence.

---

## Licenses of tools mentioned

| Tool | License |
|---|---|
| NUT (Network UPS Tools) | GPL-2.0 (free) |
| blackbox_exporter | Apache-2.0 (free) |
| Raspberry Pi OS / Debian | free (Debian social contract) |
| UPS hardware | paid hardware, but not a software license |
