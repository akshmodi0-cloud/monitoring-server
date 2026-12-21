# Host the monitoring stack on your Dell servers

This guide assumes the CURRENT setup:
- 1 S3/storage server: `s3-storage` (10.0.0.11)
- 1 production server: `prod-1` (10.0.0.12)
- 1 monitoring VM: `monitor` (10.0.0.10)
- You want monitoring on **Ubuntu Server** (22.04 or 24.04)

Replace every example IP with your real ones.

**Adding a server later:** run `bash scripts/add-server.sh <name> <ip> <role> <function>`.
It installs node_exporter and creates a Prometheus target file automatically.
Prometheus detects it in 30 seconds — no config edit, no restart. See README §11.

---

## 0. Which Dell should host monitoring?

Best: a **small VM on the storage server** (2 vCPU / 4 GB RAM / 100 GB disk) or a dedicated management host. Don't install it on a production app server — if that server dies, you lose both the app and its monitoring. Use a static IP, e.g. `10.0.0.10`.

---

## 1. Prepare the Ubuntu host (on the Dell that will run monitoring)

```bash
sudo apt update
sudo apt install -y git curl python3 ansible
sudo hostnamectl set-hostname monitor
```

Create a non-root admin user with SSH key access (example user `ops`), then do everything below as that user.

---

## 2. Clone the repo and fill in YOUR values

```bash
cd ~
git clone https://github.com/akshmodi0-cloud/monitoring-server.git
cd monitoring-server
```

Edit these files (use `nano`):

| File | What to change |
|---|---|
| `ansible/inventory.ini` | real IPs, SSH user (`ubuntu` or `ops`) |
| `.env` | `GRAFANA_ADMIN_PASSWORD` (after running bootstrap) |
| `secrets/smtp_password` | real SMTP password (after bootstrap) |
| `config/alertmanager/alertmanager.yml` | `smtp_smarthost`, `smtp_from`, `to:` |
| `ci/.env` | only if you use Gitea/Woodpecker |

---

## 3. Run the one-command setup

```bash
bash setup-linux.sh
```

It installs Docker Engine + Compose (NOT Docker Desktop), generates TLS certs and the htpasswd file, starts all 7 containers, validates all configs with `promtool`/`amtool`, and runs the synthetic alert test.

Answer **yes** when it asks to add `grafana.lan`, `prometheus.lan`, `alertmanager.lan` to `/etc/hosts`. Add the same three entries to your laptop's hosts file pointing at `10.0.0.10`.

---

## 4. Deploy node_exporter to all 5 Linux machines

From the monitoring host (or any machine that can SSH to the Dells):

```bash
cd ~/monitoring-server/ansible
ansible -i inventory.ini monitored -m ping
ansible-playbook -i inventory.ini site.yml -K   # -K asks for sudo password
```

Allow only the monitoring host to scrape port 9100 on each Dell:

```bash
# firewalld (RHEL/Rocky)
firewall-cmd --permanent --add-rich-rule='rule family="ipv4" source address=10.0.0.10 port port=9100 protocol=tcp accept'
firewall-cmd --reload

# ufw (Ubuntu/Debian) - run on each Dell
ufw allow from 10.0.0.10 to any port 9100 proto tcp
```

---

## 5. Add the real targets in Prometheus

Edit `config/prometheus/prometheus.yml` and uncomment/extend the jobs:

```yaml
  - job_name: node
    static_configs:
      - targets: ["dell-storage:9100", "dell-prod-1:9100", "dell-prod-2:9100"]
        labels:
          role: server
  - job_name: nginx
    static_configs:
      - targets: ["proxy-1:9113", "proxy-2:9113"]
        labels:
          role: proxy
  - job_name: postgres
    static_configs:
      - targets: ["dell-storage:9187"]
        labels:
          role: database
  # After Promtail is installed on the proxies (section 6), also uncomment:
  # - job_name: promtail-proxy
  #   static_configs:
  #     - targets: ["proxy-1:9080", "proxy-2:9080"]
  #       labels:
  #         role: logs
```

Reload without restarting (no metrics gap):

```bash
cd ~/monitoring-server
docker compose exec -T prometheus wget -q -O /dev/null --post-data='' http://localhost:9090/-/reload
```

Check **Status → Targets** in Prometheus: all should be green.

---

## 6. Nginx proxies (free OSS only)

### 6a. Basic metrics (nginx-prometheus-exporter)

On **each** proxy add `stub_status`:

```nginx
location /nginx_status {
    stub_status;
    allow 127.0.0.1;
    allow 10.0.0.10;      # monitoring host
    deny all;
}
```

Run the free exporter on each proxy (Apache-2.0):

```bash
docker run -d --name nginx-exporter --restart unless-stopped \
  -p 9113:9113 \
  nginx/nginx-prometheus-exporter:1.4.0 \
  --nginx.scrape-uri=http://127.0.0.1/nginx_status
```

Open port 9113 only from `10.0.0.10`.

### 6b. Log-based 5xx and p95 latency (no paid NGINX Plus)

Free `stub_status` cannot report 5xx counts or latency. We use the access log instead.

1. Copy `config/nginx/proxy-access-log.conf` into `/etc/nginx/conf.d/` on **each** proxy, add `access_log /var/log/nginx/access.log monitoring;` inside `http { }`, then `nginx -t && nginx -s reload`.
2. Install Promtail on each proxy using `config/promtail/promtail-proxy.yml`. Replace `<MONITORING_IP>` with `10.0.0.10` and `PROXY_NAME` with `proxy-1` / `proxy-2`, then start it as a service (or in Docker mounting the log file and a writable `/var/lib/promtail`).
3. Open port **9080** on each proxy only from `10.0.0.10` — Prometheus scrapes the metrics Promtail generates there.
4. Uncomment the `promtail-proxy` scrape job in `config/prometheus/prometheus.yml` (section 5) and reload Prometheus.

What you get:
- `nginx_5xx_total{proxy="proxy-1"}` → **Proxy5xxRateHigh** alert
- `nginx_request_duration_seconds_bucket{proxy="proxy-1"}` → **ProxyLatencyHigh** alert and the p95 panel
- Raw log lines in Loki (`{job="nginx"}`) → LogQL panels for p95 and 5xx, and `upstream=` shows which backend each proxy chose

---

## 7. PostgreSQL and iDRAC (when ready)

- **postgres_exporter** (Apache-2.0) on `dell-storage:9187`, using a read-only DB user (`pg_monitor`). Keep the DB password in OpenBao, not in Git.
- **iDRAC hardware**: use a free Redfish or SNMP exporter (check its LICENSE). Enable Redfish/SNMP in iDRAC and allow only `10.0.0.10`. Then add the `idrac` job in `prometheus.yml`.

---

## 8. Open the dashboards

On your laptop, add to `hosts`:
```
10.0.0.10  grafana.lan prometheus.lan alertmanager.lan
```

Then open:
- `https://grafana.lan` — basic auth user `admin` (password from `bootstrap.sh`), then Grafana `admin` / `GRAFANA_ADMIN_PASSWORD`
- `https://prometheus.lan` — Status → Targets
- `https://alertmanager.lan` — Alerts

The certificate is self-signed; the browser warning is expected.

---

## 9. Verify everything

```bash
cd ~/monitoring-server
docker compose ps
bash scripts/test-alert.sh
docker compose exec -T alertmanager amtool check-config /etc/alertmanager/alertmanager.yml
```

---

## 10. Backup

```bash
docker run --rm -v demoserver_prometheus_data:/data -v "$PWD/backups:/backup" \
  alpine tar czf /backup/prometheus-$(date +%F).tar.gz -C /data .
```

Back up `config/`, `grafana_data`, `loki_data`, `alertmanager_data` too.
