# Archiving monitoring data to MongoDB

## Important license note (read this first)

Your rule is: **only free open-source tools on your own servers**.

| Option | License | Verdict |
|---|---|---|
| Prometheus TSDB (what we use now) | Apache-2.0 | ✅ fully open source |
| MongoDB Community Server | **SSPL-1.0** | Free to self-host, but **not OSI-approved open source** — needs your approval |
| FerretDB (MongoDB-compatible, backed by PostgreSQL) | Apache-2.0 (check current LICENSE) | ✅ open-source alternative, same MongoDB driver works |
| pymongo Python driver | Apache-2.0 | ✅ free |

**Decision needed:** use MongoDB Community (SSPL, free but not OSI open source),
or FerretDB (Apache-2.0)? Both speak the MongoDB protocol, so `mongo_archiver.py`
works unchanged with either.

## Architecture (archive, not replace)

```
node_exporter / windows_exporter
        │ scrape
        ▼
   PROMETHEUS (live store, alerts, dashboards)  ← unchanged
        │ HTTP API /api/v1/query_range
        ▼
   mongo_archiver.py (every 5 min)
        │ insert/upsert
        ▼
   MongoDB / FerretDB  (long-term archive)
```

Prometheus stays authoritative. MongoDB is only for long-term reports and
queries. Do **not** point Grafana at MongoDB for live alerting.

## Local Windows demo — already connected

A `mongod` is running on this machine at `127.0.0.1:27017` with no auth, and
pymongo is installed. The archiver writes to database `monitoring`, collection
`metrics`:

```powershell
$env:MONGODB_URI='mongodb://127.0.0.1:27017'
$env:PROMETHEUS_URL='http://127.0.0.1:9090'
python scripts\mongo_archiver.py --once    # test: inserts once
python scripts\mongo_archiver.py           # continuous, every 5 minutes
```

Verified: 330 samples inserted, including `up{instance="rishi-macbook-air", ...}`.

Query the stored data:
```powershell
python -c "from pymongo import MongoClient; c=MongoClient('mongodb://127.0.0.1:27017'); d=c['monitoring']['metrics']; print(d.count_documents({})); print(d.find_one({}, {'_id':0}))"
```

## Run on Ubuntu

```bash
pip install pymongo
# Secret from OpenBao / CI - never in Git:
export MONGODB_URI='mongodb://user:password@mongodb:27017'
export PROMETHEUS_URL='http://127.0.0.1:9090'
python scripts/mongo_archiver.py
```

Sample document:
```json
{
  "metric": "up",
  "labels": {"instance": "rishi-macbook-air", "job": "devices"},
  "ts": 1766334600,
  "value": 1.0,
  "query": "up"
}
```

Indexes are created on `metric+ts` and `ts`. Re-runs upsert, so no duplicates.

## When to use this
- You need to keep more than 30 days of selected metrics.
- You already have MongoDB reporting tools and want the data there.
- You accept the license of the database you choose.

## When NOT to use this
- You only need 30 days — Prometheus already stores that for free.
- You need sub-second data — MongoDB will be much slower and larger than TSDB.
- You need alerts — those stay in Prometheus/Alertmanager.
