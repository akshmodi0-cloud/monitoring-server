#!/usr/bin/env python3
"""
mongo_archiver.py - archive Prometheus metrics into MongoDB.

WHY: Prometheus is a time-series database and is the LIVE store. MongoDB is a
     document store. This bridge copies selected metrics from the Prometheus
     HTTP API into MongoDB every 5 minutes for long-term reporting.

IMPORTANT: this is an ARCHIVE, not a replacement for Prometheus. Alert rules
           and dashboards keep reading Prometheus.

LICENSES:
  - this script: Apache-2.0
  - pymongo: Apache-2.0 (free)
  - MongoDB Community Server: SSPL-1.0 (free to self-host, but NOT OSI open source)
  - Free open-source alternative with the same wire protocol: FerretDB (Apache-2.0).
    Check its current LICENSE before use.

INSTALL:  pip install pymongo
RUN:
  export MONGODB_URI='mongodb://user:password@mongodb:27017'   # from OpenBao/CI, NOT Git
  export PROMETHEUS_URL='http://prometheus:9090'
  python scripts/mongo_archiver.py

No credentials are stored in this file.
"""
import json
import os
import sys
import time
from urllib.parse import urlencode
from urllib.request import urlopen

from pymongo import MongoClient, ASCENDING
from pymongo.errors import PyMongoError

PROM = os.environ.get('PROMETHEUS_URL', 'http://127.0.0.1:9090')
MONGO_URI = os.environ.get('MONGODB_URI')          # never hardcode
DB_NAME = os.environ.get('MONGODB_DB', 'monitoring')
COLLECTION = 'metrics'
INTERVAL = int(os.environ.get('ARCHIVE_INTERVAL', '300'))
WINDOW = os.environ.get('ARCHIVE_WINDOW', '5m')
STEP = os.environ.get('ARCHIVE_STEP', '60s')

# The metrics worth keeping long-term. Add more as needed.
METRICS = [
    'up',
    'node_cpu_seconds_total{mode="idle"}',
    'node_memory_MemAvailable_bytes',
    'node_filesystem_avail_bytes',
    'node_network_receive_bytes_total',
    'windows_cpu_time_seconds_total{mode="idle"}',
    'windows_memory_available_bytes',
]

if not MONGO_URI:
    raise SystemExit('ERROR: set MONGODB_URI in the environment (from OpenBao/CI).')

client = MongoClient(MONGO_URI, serverSelectionTimeoutMS=5000)
coll = client[DB_NAME][COLLECTION]
coll.create_index([('metric', ASCENDING), ('ts', ASCENDING)])
coll.create_index([('ts', ASCENDING)])


def query(expr):
    url = f'{PROM}/api/v1/query_range?' + urlencode({
        'query': expr, 'start': time.time() - 300, 'end': time.time(), 'step': STEP,
    })
    with urlopen(url, timeout=20) as r:
        return json.load(r)


def run_once():
    total = 0
    for expr in METRICS:
        try:
            data = query(expr)
        except Exception as e:
            print(f'query failed for {expr}: {e}', flush=True)
            continue
        docs = []
        for series in data.get('data', {}).get('result', []):
            metric_name = series.get('metric', {}).pop('__name__', expr.split('{')[0])
            for ts, value in series.get('values', []):
                try:
                    v = float(value)
                except (TypeError, ValueError):
                    continue
                docs.append({
                    'metric': metric_name,
                    'labels': series.get('metric', {}),
                    'ts': int(ts),
                    'value': v,
                    'query': expr,
                })
        if docs:
            # Upsert on metric+labelset+ts so re-runs do not duplicate data.
            for d in docs:
                coll.update_one(
                    {'metric': d['metric'], 'labels': d['labels'], 'ts': d['ts']},
                    {'$set': d}, upsert=True)
            total += len(docs)
    print(f'archived {total} samples at {time.strftime("%F %T")}', flush=True)


if __name__ == '__main__':
    if '--once' in sys.argv:
        # One-shot mode: useful to test the connection and insert once.
        run_once()
    else:
        print(f'Archiving from {PROM} to MongoDB db={DB_NAME} every {INTERVAL}s', flush=True)
        while True:
            try:
                run_once()
            except PyMongoError as e:
                print(f'MongoDB error: {e}', flush=True)
            time.sleep(INTERVAL)
