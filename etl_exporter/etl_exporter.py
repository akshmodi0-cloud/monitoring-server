#!/usr/bin/env python3
"""
etl_exporter.py - Prometheus exporter for CRM -> CRM ETL pipelines.

WHY: node_exporter knows CPU/RAM/disk, but it does NOT know that your CRM sync
     failed, is 20 minutes late, or dropped 400 records. This exporter fills
     that gap. It is the only piece of custom code in the stack.

HOW: run it on each ETL worker (or as a container). It serves /metrics on :9200.
     In production it should READ REAL STATE from your ETL tool's DB / logs.
     In --demo mode it generates fake data so you can see dashboards immediately.

LICENSE of the Python client library: prometheus_client = Apache-2.0 (free).
This file is released under Apache-2.0 as part of this project.

Install:  pip install prometheus_client
Run:      python etl_exporter.py --demo
          python etl_exporter.py --config jobs.json
"""
import argparse
import json
import random
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

from prometheus_client import CONTENT_TYPE_LATEST, CollectorRegistry, Gauge, Histogram, Counter, generate_latest

# We build our own registry so the demo cannot interfere with default metrics.
REG = CollectorRegistry()

JOB_INFO = Gauge("etl_job_info", "ETL job metadata (always 1)",
                 ["job", "source_crm", "target_crm", "schedule"], registry=REG)
LAST_SUCCESS = Gauge("etl_job_last_success_timestamp_seconds",
                     "Unix time of the last successful run", ["job"], registry=REG)
DURATION = Histogram("etl_job_duration_seconds", "Job runtime in seconds",
                     ["job", "source_crm", "target_crm"], registry=REG)
RECORDS = Counter("etl_records_total", "Records processed by status",
                  ["job", "source_crm", "target_crm", "entity", "status"], registry=REG)
LAG = Gauge("etl_sync_lag_seconds", "How far behind the source CRM we are",
            ["job", "source_crm", "target_crm"], registry=REG)
QUEUE = Gauge("etl_queue_depth", "Records waiting to be processed",
              ["job", "source_crm", "target_crm"], registry=REG)
DLQ = Gauge("etl_dead_letter_queue_depth", "Records in the dead letter queue",
            ["job"], registry=REG)
RETRIES = Counter("etl_retries_total", "Retry attempts", ["job"], registry=REG)
API_REQ = Counter("etl_api_requests_total", "CRM API calls",
                  ["system", "status"], registry=REG)
API_LAT = Histogram("etl_api_duration_seconds", "CRM API call duration",
                    ["system"], registry=REG)

# ---- Example job list. Replace with your REAL CRM-to-CRM jobs. ---------------
DEFAULT_JOBS = [
    {"name": "contacts_sync", "source_crm": "salesforce-prod",
     "target_crm": "hubspot-prod", "entity": "Contact", "schedule": "*/15 * * * *"},
    {"name": "accounts_sync", "source_crm": "salesforce-prod",
     "target_crm": "hubspot-prod", "entity": "Account", "schedule": "*/30 * * * *"},
    {"name": "deals_sync", "source_crm": "hubspot-prod",
     "target_crm": "dynamics365-prod", "entity": "Deal", "schedule": "*/15 * * * *"},
]


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        if self.path not in ("/metrics", "/"):
            self.send_response(404)
            self.end_headers()
            return
        data = generate_latest(REG)
        self.send_response(200)
        self.send_header("Content-Type", CONTENT_TYPE_LATEST)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)


def load_jobs(path):
    if not path:
        return DEFAULT_JOBS
    with open(path, encoding="utf-8") as f:
        return json.load(f)["jobs"]


def register(jobs):
    for j in jobs:
        labels = (j["name"], j["source_crm"], j["target_crm"])
        JOB_INFO.labels(*labels, j.get("schedule", "")).set(1)
        LAST_SUCCESS.labels(j["name"]).set(time.time())
        # Seed counters so graphs are not empty on first scrape.
        RECORDS.labels(*labels, j["entity"], "loaded").inc(0)
        RECORDS.labels(*labels, j["entity"], "failed").inc(0)
        LAG.labels(*labels).set(0)
        QUEUE.labels(*labels).set(0)
        DLQ.labels(j["name"]).set(0)
        RETRIES.labels(j["name"]).inc(0)
        API_REQ.labels("source_crm", "200").inc(0)
        API_REQ.labels("target_crm", "200").inc(0)


def demo_loop(jobs, interval):
    """Generate realistic fake activity: normally healthy, occasional failures."""
    tick = 0
    while True:
        tick += 1
        for j in jobs:
            labels = (j["name"], j["source_crm"], j["target_crm"])
            n = random.randint(40, 160)
            failures = random.randint(0, 6)
            RECORDS.labels(*labels, j["entity"], "loaded").inc(n)
            RECORDS.labels(*labels, j["entity"], "failed").inc(failures)
            DURATION.labels(*labels).observe(random.uniform(8, 45))
            LAST_SUCCESS.labels(j["name"]).set(time.time())
            LAG.labels(*labels).set(random.randint(5, 90))
            QUEUE.labels(*labels).set(random.randint(0, 250))
            if failures:
                RETRIES.labels(j["name"]).inc(failures)
                DLQ.labels(j["name"]).set(random.randint(0, 4))
            for system in ("source_crm", "target_crm"):
                API_REQ.labels(system, "200").inc(n)
                API_REQ.labels(system, "429").inc(random.randint(0, 2))
                API_LAT.labels(system).observe(random.uniform(0.05, 0.8))
        time.sleep(interval)


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--port", type=int, default=9200)
    p.add_argument("--config", help="JSON file with your real job list")
    p.add_argument("--demo", action="store_true", help="generate fake data")
    p.add_argument("--interval", type=int, default=15)
    args = p.parse_args()

    jobs = load_jobs(args.config)
    register(jobs)
    if args.demo:
        import threading
        threading.Thread(target=demo_loop, args=(jobs, args.interval), daemon=True).start()

    print("ETL exporter listening on :%d  jobs=%d  demo=%s" %
          (args.port, len(jobs), args.demo), flush=True)
    ThreadingHTTPServer(("0.0.0.0", args.port), Handler).serve_forever()


if __name__ == "__main__":
    main()
