# Monitoring Server — setup and troubleshooting

A complete, **free and open-source** monitoring stack for our current servers:
**1 S3 server + 1 production server**, plus a monitoring VM.

Everything runs on **your own Linux servers** with Docker Engine + Compose. No cloud accounts, no paid tiers.

Adding another server later is automatic — see section 10.

---

## 1. What we monitor


| Source | Agent | Port | What you learn |
|---|---|---|---|
| S3/storage server | `node_exporter` | 9100 | CPU, RAM, disk, disk I/O, network |
| Production server | `node_exporter` | 9100 | CPU, RAM, disk, disk I/O, network |
| New servers you add | `node_exporter` (auto-installed) | 9100 | Same metrics, detected in 30 seconds |
| Nginx proxies (optional, later) | `nginx-prometheus-exporter` + `stub_status` | 9113 | Requests/sec, connections, proxy up/down |
| PostgreSQL (optional, later) | `postgres_exporter` | 9187 | DB up, connections, slow queries |
| Dell iDRAC (optional, later) | Redfish or SNMP exporter | 9116 | Fans, PSU, temperatures, RAID |
| Nginx access logs (optional) | Promtail → Loki | — | 5xx rate, p95 latency, error details |

### Data flow

```
EXPORTERS (on each server) ──scrape──▶ PROMETHEUS ──rules──▶ ALERTMANAGER ──▶ EMAIL / ntfy
        │                                  │
        │                                  ▼
        └──logs──▶ PROMTAIL ──▶ LOKI ──▶ GRAFANA ◀── queries Prometheus + Loki
                                              ▲
                                              │ HTTPS + basic auth (Nginx)
                                           YOUR BROWSER

Gitea ──push──▶ Woodpecker ──promtool check──▶ docker compose up -d ──▶ /-/reload
```

---

## 2. Free tools and their licenses

| Tool | License | Paid tier we avoid |
|---|---|---|
| Prometheus, Alertmanager, node_exporter, postgres_exporter, snmp_exporter | Apache-2.0 | — |
| Grafana OSS | AGPL-3.0 | Grafana Cloud / Enterprise |
| Loki, Promtail | AGPL-3.0 | Grafana Enterprise Logs |
| nginx-prometheus-exporter | Apache-2.0 | NGINX Plus features |
| NGINX Open Source (reverse proxy) | BSD-style free license | NGINX Plus |
| Docker Engine + Compose | Apache-2.0 | Docker Desktop (do not install it) |
| Ansible core | GPL-3.0 | Automation Platform / Tower |
| Gitea | MIT | — |
| Woodpecker CI | Apache-2.0 | hosted Woodpecker Cloud |
| Harbor or `registry:2` | Apache-2.0 | — |
| OpenBao | MPL-2.0 | Vault Enterprise |
| ntfy (optional) | Apache-2.0 | hosted ntfy.sh (we self-host) |

AGPL note: using Grafana/Loki unmodified on your own servers is free. If you modify them and offer them over a network, you must publish your changes.

---

## 3. Folder map

```
.env.example                     sample env vars (copy to .env, never commit it)
docker-compose.yml               the whole monitoring stack
.woodpecker.yml / Jenkinsfile    CI pipeline (pick ONE)
config/prometheus/               prometheus.yml + rules/alerts.yml (10 rules)
config/prometheus/targets/instances.yml  the instance list (add a VM here, no restart)
config/alertmanager/             routes, email, optional ntfy, inhibition
config/grafana/                  grafana.ini + auto-provisioned datasources/dashboards
config/loki/, config/promtail/   optional log stack (promtail-proxy.yml = Nginx proxies)
config/nginx/proxy-access-log.conf  free Nginx log format for 5xx + p95 latency
config/nginx/                    TLS + basic-auth reverse proxy (certs/ and auth/ are git-ignored)
ansible/                         inventory + node_exporter role
ci/                              Gitea + Woodpecker + registry:2 compose file
scripts/                         bootstrap, test-alert, OpenBao secret loader
secrets/                         local secret files (git-ignored)
```

---

## 4. Quick start

### Prerequisites
- One Linux VM for monitoring (start with 2 vCPU / 4 GB / 100 GB disk).
- Docker Engine + Compose plugin: `curl -fsSL https://get.docker.com | sh`.
- SSH key access from your admin machine to every server.
- DNS or `/etc/hosts` entries: `grafana.lan`, `prometheus.lan`, `alertmanager.lan` → monitoring IP.

### Ubuntu Server notes — yes, it works

Every component is distro-independent: the same Docker images and the same
`node_exporter` Linux binary run on Ubuntu, Debian, RHEL, CentOS and Rocky.
Only four small things are Ubuntu-specific:

```bash
# 1. Docker Engine + Compose plugin (NOT Docker Desktop)
curl -fsSL https://get.docker.com | sudo sh
sudo usermod -aG docker $USER      # log out and back in afterwards

# 2. Tools used by bootstrap.sh and by the Ansible control node
sudo apt update
sudo apt install -y apache2-utils openssl python3 ansible

# 3. Ubuntu's default SSH user is usually "ubuntu", not "ops".
#    Edit ansible/inventory.ini -> ansible_user=ubuntu
#    Give that user passwordless sudo, OR run the playbook with --ask-become-pass

# 4. Firewall: use ufw (commands are in section 5 below)
```

The `node_exporter` systemd unit works unchanged on Ubuntu 20.04/22.04/24.04
(`/usr/sbin/nologin` and `ProtectSystem=strict` are both supported). Gitea's
`1000:1000` user also matches Ubuntu's first created user.

### Three ready-to-run scripts

| Where | Script | What it does |
|---|---|---|
| Ubuntu Server | `bash setup-linux.sh` | Installs Docker/Ansible, generates local secrets, starts all 7 containers, validates configs, runs the demo alert test. |
| Windows / OpenCode | `powershell -ExecutionPolicy Bypass -File .\run-opencode.ps1` | Downloads the official free `promtool`/`amtool` binaries and validates every config locally. Add `-StartLocal` to open a temporary Prometheus UI at `http://127.0.0.1:9090`. |
| Windows / OpenCode | `start-demo.bat` | One click: starts mock exporter, Prometheus, Alertmanager and Grafana, then prints status and URLs. |

### Steps
```bash
cd ~/demoserver

# 1. create local, git-ignored files and TLS/auth material
bash scripts/bootstrap.sh

# 2. EDIT these before continuing:
#    .env                                  (GRAFANA_ADMIN_PASSWORD)
#    secrets/smtp_password                 (real SMTP password)
#    config/alertmanager/alertmanager.yml  (smtp_smarthost, smtp_from, to:)
#    ansible/inventory.ini                 (real server IPs)
#    ci/.env                               (OAuth client/secret, agent secret)

# 3. start monitoring
docker compose up -d
docker compose ps

# 4. deploy node_exporter to all 5 Linux hosts
cd ansible
ansible -i inventory.ini monitored -m ping
ansible-playbook -i inventory.ini site.yml --check --diff
ansible-playbook -i inventory.ini site.yml

# 5. back at the repo root: uncomment the real node/nginx/postgres jobs in
#    config/prometheus/prometheus.yml, then reload without a restart:
cd ..
docker compose exec -T prometheus wget -q -O /dev/null --post-data='' http://localhost:9090/-/reload

# 6. start the CI stack (optional but recommended)
docker compose -f ci/compose.ci.yml --env-file ci/.env up -d

# 7. validate everything manually
docker run --rm -v "$PWD/config:/config" prom/prometheus:v2.53.0 \
  promtool check config /config/prometheus/prometheus.yml
docker run --rm -v "$PWD/config:/config" prom/prometheus:v2.53.0 \
  promtool check rules /config/prometheus/rules/alerts.yml
docker compose exec -T alertmanager amtool check-config /etc/alertmanager/alertmanager.yml
```

### Web UIs
From a machine that can reach the monitoring host, add the three hostnames to `hosts`/DNS, then open:

- `https://grafana.lan` — user `admin`, Grafana password from `.env`, then the Nginx basic-auth prompt (user `admin`, password from `bootstrap.sh`).
- `https://prometheus.lan` — Nginx basic auth only.
- `https://alertmanager.lan` — Nginx basic auth only.

The certificate is self-signed, so your browser will warn. That is expected in a lab. For production, replace it with a free Let's Encrypt certificate.

---

## 5. Firewall ports

Rule of thumb: **only port 443 is open to your LAN; localhost ports are for SSH-tunnelled debugging only.**

| Host | Port | Allow from | Why |
|---|---|---|---|
| Monitoring | 443/tcp | admin IPs | HTTPS + basic auth UIs |
| Monitoring | 22/tcp | your IP | SSH |
| Monitoring | 9090/3000/9093 | nobody remote | bound to `127.0.0.1` already |
| Dell servers | 9100/tcp | monitoring IP only | node_exporter scrape |
| Proxies | 9113/tcp | monitoring IP only | nginx exporter scrape |
| Proxies | 80/443/tcp | world | your actual website |
| PostgreSQL host | 9187/tcp | monitoring IP only | postgres_exporter |
| PostgreSQL host | 5432/tcp | app servers only | database |
| iDRAC | 443 or 161 | monitoring IP only | Redfish / SNMP |

**firewalld (RHEL):**
```bash
firewall-cmd --permanent --add-service=https
firewall-cmd --permanent --add-rich-rule='rule family="ipv4" source address=<YOUR-IP> port port=22 protocol=tcp accept'
firewall-cmd --permanent --add-rich-rule='rule family="ipv4" source address=<MONITOR-IP> port port=9100 protocol=tcp accept'
firewall-cmd --reload
firewall-cmd --list-all
```

**ufw (Debian/Ubuntu):** always allow your own SSH FIRST.
```bash
ufw allow from <YOUR-IP> to any port 22 proto tcp
ufw allow from <MONITOR-IP> to any port 9100 proto tcp
ufw allow 443/tcp
ufw enable
ufw status numbered
```

---

## 6. Secrets policy (very important)

- **Never commit** `.env`, `ci/.env`, `*.key`, `*.crt`, `secrets/smtp_password`, `config/nginx/auth/htpasswd`. `.gitignore` already blocks them.
- Passwords are read at deploy time from **OpenBao** (free, MPL-2.0):
  ```bash
  bao kv put secret/monitoring grafana_admin_password=... smtp_password=... woodpecker_agent_secret=...
  BAO_TOKEN=<token> bash scripts/secrets-from-openbao.sh
  set -a; . ./.env.secrets; set +a
  ```
- `BAO_TOKEN` itself must come from your CI secret store or your shell — never from a file in Git.
- Alertmanager reads the SMTP password from a **file** (`smtp_auth_password_file`) because it does not support `${VAR}` expansion in its config.

---

## 7. Daily operations

```bash
docker compose ps                       # what is running
docker compose logs -f prometheus       # follow logs
docker compose down                     # stop everything (data is kept)
docker compose restart grafana          # restart one service
# reload config/rules with NO restart (no metrics gap):
docker compose exec -T prometheus wget -q -O /dev/null --post-data='' http://localhost:9090/-/reload
```

### Where data is stored and how long we keep it

| Data | Docker volume | Retention |
|---|---|---|
| Metrics | `prometheus_data` → `/prometheus` | 30 days (`PROMETHEUS_RETENTION` in `.env`) |
| Logs | `loki_data` → `/loki/chunks` | 7 days (`limits_config.retention_period`) |
| Grafana users/dashboards | `grafana_data` → `/var/lib/grafana` | until deleted |
| Alertmanager state | `alertmanager_data` → `/alertmanager` | until deleted |
| Promtail read position | `promtail_positions` → `/tmp` | until deleted |

Check with:
```bash
docker volume ls
docker volume inspect demoserver_prometheus_data
```
Volumes survive `docker compose down`. They are deleted only by `docker compose down -v`.

### Optional: archive metrics to MongoDB

Prometheus remains the live store. An optional free bridge copies selected
metrics into MongoDB every 5 minutes for long-term reporting:

```bash
# set real credentials in .env / OpenBao, never in Git
docker compose --profile mongodb up -d
```

Default stack stays **7 containers**; the two extra services (`mongodb`,
`mongo-archiver`) only start with the `mongodb` profile.

**License warning:** MongoDB Community Server is **SSPL-1.0** — free to
self-host but **not OSI open source**. FerretDB (Apache-2.0, check current
LICENSE) is an open-source MongoDB-compatible alternative that works with the
same script. Details: `docs/MONGODB-ARCHIVE.md`.

### Back up (and restore)

```bash
bash scripts/backup-data.sh       # writes backups/<timestamp>/
bash scripts/restore-data.sh backups/<timestamp>   # DELETES current data first
```

Automate daily backups with cron:
```bash
0 2 * * * cd /home/ops/monitoring-server && bash scripts/backup-data.sh
```
Copy the backup folder to another disk or host:
```bash
scp -r backups/<timestamp> user@other-host:/backups/
```

On the Windows/OpenCode demo, data is stored in `data/prometheus`,
`data/alertmanager` and `data/grafana` inside this repo (git-ignored), so it
survives a restart — unlike the old Temp-folder location.

---

## 8. Testing that alerts really work

```bash
bash scripts/test-alert.sh
```

It stops node_exporter, waits 100 seconds, checks that `ServerDown` is firing in both Prometheus and Alertmanager, restarts it, and checks that the alert clears. Also test the CI gate: change `for: 5m` to `for: 5x` in `alerts.yml`, push it, and confirm Woodpecker **fails** at `promtool check rules` without deploying.

---

## 9. Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| Target red `DOWN` | Wrong IP, exporter down, firewall | `curl <ip>:9100/metrics` from monitoring host; check firewall |
| `No data` in upload panels | App metrics not exposed yet | Add `upload_bytes_total` / `upload_requests_total` to the app |
| `Proxy5xxRateHigh` never fires | Nginx log has no `status=`, Promtail not on proxies | Check the `log_format` and `curl promtail:9080/metrics | grep nginx_5xx` |
| No email | Wrong SMTP host/TLS or secret | `docker compose logs alertmanager`; verify `secrets/smtp_password` |
| Grafana login loop | `root_url` does not match the URL | Set `[server] root_url` to `https://grafana.lan/` and restart |
| Browser certificate warning | Self-signed cert | Expected in lab; import the cert or use Let's Encrypt |
| Compose secret not found | Example file was not copied | `cp secrets/smtp_password.example secrets/smtp_password` |
| `promtool` error after edit | YAML syntax or bad rule | Fix and re-run `promtool check rules`; CI does this automatically |
| Disk filling fast | Loki/Prometheus retention | Lower `retention_period` in Loki and `--storage.tsdb.retention.time` in Compose |

---

## 10. Automatic monitoring when you add a server

Current infrastructure: **1 S3 server + 1 production server + monitoring VM**.
When you add another server, run ONE command on the monitoring host:

```bash
bash scripts/add-server.sh prod-2 10.0.0.13 server production
```

That script:
1. adds the server to `ansible/inventory.ini`,
2. installs `node_exporter` on it with Ansible,
3. writes `config/prometheus/targets/auto/prod-2.yml`.

Prometheus watches `targets/instances.yml` **and** `targets/auto/*.yml` using
`file_sd_configs`. It picks up the new file within **30 seconds — no restart,
no editing `prometheus.yml`**. Remove the file to stop monitoring a server.

Dashboard **06 - Instances Overview** lists every server automatically.

---

## 11. Monitoring instances (VMs, extra servers, containers)

**Yes — this stack monitors instances.** In Prometheus, an "instance" is any
machine that runs `node_exporter` and exposes `/metrics` on port 9100. That
includes physical Dell servers, VMs on those servers, and even containers.

The list of instances lives in `config/prometheus/targets/instances.yml`:

```yaml
- targets: ["10.0.0.12:9100"]
  labels:
    instance_name: prod-2
    role: server
    function: application
```

To add a new instance:
1. Install `node_exporter` on it (`ansible-playbook -i inventory.ini site.yml`).
2. Add a block to `instances.yml` with its IP and labels.
3. Save. Prometheus re-reads the file every 30s — **no restart, no config edit**.

Uncomment the `instances` job (with `file_sd_configs`) in `prometheus.yml`.
Dashboard **06 - Instances Overview** shows one row per instance: UP, CPU %,
memory %, disk %, plus a UP/DOWN count graph.

---

## 12. What to learn next

1. Add `postgres_exporter` and the iDRAC exporter, then uncomment their scrape jobs.
2. Add a real upload metrics endpoint in your application.
3. Replace the self-signed certificate with Let's Encrypt.
4. Move all CI secrets fully into OpenBao and rotate them regularly.
5. Add a dead-man's-switch alert so you know when monitoring itself stops.
