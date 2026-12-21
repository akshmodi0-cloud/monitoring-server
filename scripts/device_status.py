#!/usr/bin/env python3
"""
device_status.py - tiny local web page showing LIVE up/down of every target.

WHY: a fresher should not have to read JSON. This shows a green UP / red DOWN
     badge per device and refreshes automatically every 5 seconds.

HOW: python scripts/device_status.py  -> open http://127.0.0.1:8767
It reads Prometheus at http://127.0.0.1:9090. No extra dependencies.

License: Apache-2.0 (part of this free project).
"""
import json
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.request import urlopen

PROM = 'http://127.0.0.1:9090/api/v1/targets'

PAGE = """<!DOCTYPE html><html><head><meta charset="utf-8">
<title>Live device status</title>
<style>
body{background:#0d1117;color:#e6edf3;font-family:Segoe UI,Arial,sans-serif;margin:0;padding:24px}
h1{color:#58a6ff;margin-top:0}.sub{color:#8b949e;margin-bottom:20px}
table{border-collapse:collapse;width:100%;max-width:1000px;background:#161b22}
th,td{border:1px solid #30363d;padding:10px 12px;text-align:left;font-size:14px}
th{color:#8b949e}.up{color:#3fb950;font-weight:bold}.down{color:#f85149;font-weight:bold}
.unknown{color:#d29922;font-weight:bold}.note{color:#8b949e;font-size:12px;margin-top:16px}
</style></head><body>
<h1>Live monitoring status</h1>
<div class="sub">Auto-refreshing every 5 seconds from Prometheus</div>
<table><thead><tr><th>Job</th><th>Instance</th><th>State</th><th>Scrape URL</th><th>Last error</th></tr></thead>
<tbody id="rows"><tr><td colspan="5">Loading...</td></tr></tbody></table>
<div class="note">Green = UP, red = DOWN. DOWN on rishi-macbook-air means node_exporter is not answering on the Mac yet.</div>
<script>
function esc(s){return String(s||'').replace(/[&<>]/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;'}[c]));}
async function load(){
  try{
    const r=await fetch('/api/targets'); const j=await r.json();
    const rows=j.data.activeTargets.map(t=>{
      const h=t.health||'unknown';
      const cls=h==='up'?'up':(h==='down'?'down':'unknown');
      return '<tr><td>'+esc(t.labels.job)+'</td><td>'+esc(t.labels.instance)+'</td>'+
             '<td class="'+cls+'">'+h.toUpperCase()+'</td><td>'+esc(t.scrapeUrl)+'</td>'+
             '<td>'+esc(t.lastError||'-')+'</td></tr>';
    }).join('');
    document.getElementById('rows').innerHTML=rows||'<tr><td colspan="5">No targets</td></tr>';
  }catch(e){document.getElementById('rows').innerHTML='<tr><td colspan="5">Prometheus not reachable</td></tr>';}
}
load(); setInterval(load,5000);
</script></body></html>"""

class H(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        if self.path.startswith('/api/targets'):
            try:
                with urlopen(PROM, timeout=5) as r:
                    data = r.read()
                self.send_response(200)
                self.send_header('Content-Type', 'application/json')
            except Exception as e:
                data = json.dumps({'error': str(e)}).encode()
                self.send_response(502)
                self.send_header('Content-Type', 'application/json')
            self.send_header('Content-Length', str(len(data)))
            self.end_headers()
            self.wfile.write(data)
        else:
            data = PAGE.encode()
            self.send_response(200)
            self.send_header('Content-Type', 'text/html; charset=utf-8')
            self.send_header('Content-Length', str(len(data)))
            self.end_headers()
            self.wfile.write(data)

print('Live device status: http://127.0.0.1:8767', flush=True)
ThreadingHTTPServer(('127.0.0.1', 8767), H).serve_forever()
