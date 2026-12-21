# CRM → CRM ETL monitoring (our company's use case)

Our local server is the **ETL engine**: it extracts data from one CRM, transforms
it, and loads it into another CRM. The monitoring server watches three layers:

```
   SOURCE CRM (e.g. Salesforce)            TARGET CRM (e.g. HubSpot / Dynamics)
        │  API (token in OpenBao)                 ▲  API (token in OpenBao)
        │                                          │
        ▼                                          │
   ┌──────────────────────────────────────────────┐ │
   │  LOCAL SERVER - ETL engine                   │ │
   │  jobs: contacts_sync, accounts_sync, deals...│─┘
   │  etl_exporter :9200                          │
   │    records_total / failed / lag / queue / DLQ│
   └──────────────────┬───────────────────────────┘
                      │ scrape /metrics every 15s
                      ▼
              PROMETHEUS (local monitoring server)
                      │
        ┌─────────────┴─────────────┐
        ▼                           ▼
   GRAFANA                     ALERTMANAGER
   07 ETL Pipeline             9 ETL alerts -> email / ntfy
   08 CRM API Health
        ▲
        │ probes (no credentials)
   BLACKBOX EXPORTER :9115 ──▶ source CRM / target CRM health endpoint
```

## What each part answers

| Question | Component | Metric / dashboard |
|---|---|---|
| Did the job run at all? | `etl_exporter` | `etl_job_last_success_timestamp_seconds` → `ETLJobStopped` |
| How much data moved? | `etl_exporter` | `rate(etl_records_total{status="loaded"}[5m])` → dashboard 07 |
| Are records failing? | `etl_exporter` | `status="failed"` → `ETLHighFailureRate` |
| Are we behind the source? | `etl_exporter` | `etl_sync_lag_seconds` → `ETLSyncLagHigh` |
| Is a queue piling up? | `etl_exporter` | `etl_queue_depth`, `etl_dead_letter_queue_depth` |
| Is the source CRM up? | `blackbox_exporter` | `probe_success{job="crm-source-probe"}` |
| Is the target CRM up? | `blackbox_exporter` | `probe_success{job="crm-target-probe"}` |
| Are credentials/rate limits failing? | `etl_exporter` | `etl_api_requests_total{status=~"401|403|429"}` |

## Secrets rule

CRM usernames, API tokens and client secrets **never** go in `jobs.json`, Git,
Grafana or Prometheus config. Put them in **OpenBao** (free, MPL-2.0) or encrypted
CI variables. The ETL app reads them at runtime. `jobs.json` only holds names,
entity types and schedules.

## Free tools / licenses

| Tool | License |
|---|---|
| `prometheus_client` (Python library in ETL exporter) | Apache-2.0 |
| blackbox_exporter | Apache-2.0 |
| Prometheus / Alertmanager / node_exporter | Apache-2.0 |
| Grafana OSS / Loki / Promtail | AGPL-3.0 |
| Python base image | PSF License |

## Setup on the local ETL server

```bash
cd ~/monitoring-server
cp etl_exporter/jobs.json.example etl_exporter/jobs.json
nano etl_exporter/jobs.json            # your real CRM jobs, NO passwords
# edit config/prometheus/prometheus.yml: uncomment 'etl' and the two probe jobs,
# and replace example CRM URLs with your real health endpoints
docker compose up -d
docker compose exec -T prometheus wget -q -O /dev/null --post-data='' http://localhost:9090/-/reload
```

Open dashboards **07 - ETL Pipeline Overview** and **08 - CRM API Health**.
