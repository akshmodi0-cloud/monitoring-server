import os, zipfile, datetime
from reportlab.lib.pagesizes import A4
from reportlab.lib.units import mm
from reportlab.lib import colors
from reportlab.lib.styles import getSampleStyleSheet, ParagraphStyle
from reportlab.platypus import (SimpleDocTemplate, Paragraph, Spacer, Table,
                                TableStyle, Image, PageBreak, Preformatted)

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..'))
OUT = os.path.abspath(os.path.join(ROOT, '..', 'monitoring-artifacts'))
os.makedirs(OUT, exist_ok=True)

styles = getSampleStyleSheet()
styles.add(ParagraphStyle(name='TitleBig', parent=styles['Title'], fontSize=26, textColor=colors.HexColor('#0B3D91'), spaceAfter=8))
styles.add(ParagraphStyle(name='Sub', parent=styles['Normal'], fontSize=11, textColor=colors.HexColor('#555555')))
styles.add(ParagraphStyle(name='H2x', parent=styles['Heading2'], textColor=colors.HexColor('#0B3D91'), spaceBefore=14, spaceAfter=6))
styles.add(ParagraphStyle(name='Bodyx', parent=styles['Normal'], fontSize=10, leading=14))

story = []

def h1(t): story.append(Paragraph(t, styles['TitleBig']))
def h2(t): story.append(Paragraph(t, styles['H2x']))
def p(t): story.append(Paragraph(t, styles['Bodyx']))
def sp(h=6): story.append(Spacer(1, h))
def pre(t): story.append(Preformatted(t, styles['Code']))
def table(data, widths=None):
    t = Table(data, colWidths=widths, hAlign='LEFT')
    t.setStyle(TableStyle([
        ('BACKGROUND', (0,0), (-1,0), colors.HexColor('#0B3D91')),
        ('TEXTCOLOR', (0,0), (-1,0), colors.white),
        ('FONTNAME', (0,0), (-1,0), 'Helvetica-Bold'),
        ('FONTSIZE', (0,0), (-1,-1), 8.5),
        ('GRID', (0,0), (-1,-1), 0.4, colors.HexColor('#AAAAAA')),
        ('VALIGN', (0,0), (-1,-1), 'TOP'),
        ('ROWBACKGROUNDS', (0,1), (-1,-1), [colors.white, colors.HexColor('#F2F5FA')]),
        ('LEFTPADDING', (0,0), (-1,-1), 5), ('RIGHTPADDING', (0,0), (-1,-1), 5),
        ('TOPPADDING', (0,0), (-1,-1), 4), ('BOTTOMPADDING', (0,0), (-1,-1), 4),
    ]))
    story.append(t)
    sp(8)

def img(name, caption, width=170*mm):
    path = os.path.join(ROOT, 'docs', name)
    if os.path.exists(path):
        from PIL import Image as PILImage
        iw, ih = PILImage.open(path).size
        w = min(width, 170*mm)
        story.append(Image(path, width=w, height=w*ih/iw))
        p('<i>%s</i>' % caption)
        sp(8)

# ---- Cover ------------------------------------------------------------------
h1('Monitoring Server')
p('<b>Free open-source monitoring for 1 S3 server + 1 production server</b>')
p('with automatic monitoring when new servers are added.')
sp(6)
p('Generated: %s &nbsp;|&nbsp; Repository: github.com/akshmodi0-cloud/monitoring-server' % datetime.date.today())
sp(10)

h2('1. What this system does')
p('Small agents called exporters expose numbers at a /metrics URL. Prometheus pulls those numbers every 15 seconds '
  'and stores them with timestamps. Rules check the numbers. Grafana draws graphs. Alertmanager sends email or ntfy '
  'when a rule stays true long enough. Everything runs on our own Linux servers with Docker Engine + Compose — no paid services.')
sp(4)
pre('''EXPORTERS (node_exporter on each server)
        |  scrape /metrics every 15s
        v
   PROMETHEUS --alert rules--> ALERTMANAGER --> EMAIL / ntfy
        |
        v
   GRAFANA <-- Prometheus + Loki
        ^
   PROMTAIL --> LOKI  (logs)

Gitea --push--> Woodpecker --promtool check--> docker compose up''')
sp(6)

h2('2. Current infrastructure')
table([
    ['Server', 'Address', 'Role', 'What we learn'],
    ['s3-storage', '10.0.0.11', 'server', 'S3 storage: CPU, RAM, disk, disk I/O, network'],
    ['prod-1', '10.0.0.12', 'server', 'Production app: CPU, RAM, disk, disk I/O, network'],
    ['monitor', '10.0.0.10', 'monitoring', 'Prometheus, Grafana, Alertmanager, Loki, Nginx proxy'],
], [30*mm, 30*mm, 28*mm, 82*mm])

h2('3. Automatic monitoring for new servers')
p('One command installs node_exporter and registers the server. Prometheus watches the target folder, so the new server '
  'appears within 30 seconds — no config edit and no restart.')
pre('''bash scripts/add-server.sh prod-2 10.0.0.13 server production

1. adds prod-2 to ansible/inventory.ini
2. runs the Ansible playbook to install node_exporter
3. writes config/prometheus/targets/auto/prod-2.yml

Prometheus file_sd_configs reloads targets/auto/*.yml every 30s.''')

h2('4. Components and licenses (all free)')
table([
    ['Tool', 'License', 'Purpose'],
    ['Prometheus / Alertmanager / node_exporter', 'Apache-2.0', 'Metrics, rules, notifications'],
    ['Grafana OSS', 'AGPL-3.0', 'Dashboards'],
    ['Loki / Promtail', 'AGPL-3.0', 'Log collection and search'],
    ['NGINX Open Source', 'BSD-style', 'HTTPS + basic auth proxy'],
    ['Docker Engine + Compose', 'Apache-2.0', 'Run the stack (NOT Docker Desktop)'],
    ['Ansible core', 'GPL-3.0', 'Install node_exporter on servers'],
    ['Gitea / Woodpecker CI', 'MIT / Apache-2.0', 'Git + validation pipeline'],
    ['OpenBao', 'MPL-2.0', 'Passwords and keys'],
], [62*mm, 28*mm, 80*mm])

story.append(PageBreak())
h2('5. The 10 alert rules')
table([
    ['Alert', 'Condition', 'For'],
    ['ServerDown', 'up == 0', '1m'],
    ['HighCPU', 'CPU > 85%', '5m'],
    ['HighMemory', 'Memory > 90%', '5m'],
    ['HighDiskUsage', 'Disk > 80%', '5m'],
    ['DiskIOLatencyHigh', 'Read/write latency > 50 ms', '5m'],
    ['NetworkSaturation', 'Receive > 90% of NIC speed', '5m'],
    ['Proxy5xxRateHigh', 'Nginx 5xx > 1/s (from logs)', '2m'],
    ['FailedUploadsIncreasing', '> 10 failed uploads in 10m', '2m'],
    ['DatabaseDown', 'pg_up == 0 or up == 0', '1m'],
    ['ProxyLatencyHigh', 'p95 log latency > 2s', '5m'],
], [55*mm, 90*mm, 25*mm])

h2('6. Six Grafana dashboards')
table([
    ['#', 'Dashboard', 'Shows'],
    ['01', 'Upload Throughput', 'Bytes/sec and uploads/sec'],
    ['02', 'Failed Uploads', 'Failure rate and 1-hour total'],
    ['03', 'Storage Disk Usage', 'Disk used %, free bytes, I/O latency'],
    ['04', 'Network Traffic', 'Bits in/out, NIC errors'],
    ['05', 'Proxy Latency & 5xx', 'Requests/sec, p95, 5xx from logs'],
    ['06', 'Instances Overview', 'Every server: UP, CPU %, RAM %, disk %'],
], [12*mm, 55*mm, 103*mm])

h2('7. Verification actually run')
table([
    ['Check', 'Result'],
    ['promtool check config', 'SUCCESS — valid'],
    ['promtool check rules', 'SUCCESS — 10 rules'],
    ['promtool test rules (ServerDown)', 'SUCCESS'],
    ['amtool check-config', 'SUCCESS — route + 2 inhibition rules'],
    ['YAML / JSON parse (27 files)', 'No errors'],
    ['docker compose services', '7 containers'],
], [95*mm, 75*mm])

story.append(PageBreak())
h2('8. Proof screenshots')
img('grafana-instances-overview.png', 'Grafana 06 — Instances Overview: CPU %, memory %, disk %, UP/DOWN count')
img('grafana-network-traffic.png', 'Grafana 04 — Network Traffic (IN/OUT)')
img('grafana-storage-disk.png', 'Grafana 03 — Storage Disk Usage')
img('grafana-failed-uploads.png', 'Grafana 02 — Failed Uploads')

story.append(PageBreak())
h2('8b. More proof screenshots')
img('grafana-proxy-latency.png', 'Grafana 05 — Proxy Latency & 5xx')
img('prometheus-targets.png', 'Prometheus Targets — one healthy, one deliberately dead')
img('prometheus-alerts.png', 'Prometheus Alerts — ServerDown firing')
img('alertmanager-serverdown.png', 'Alertmanager — ServerDown with env="lab"')

story.append(PageBreak())
h2('9. Run it')
pre('''# Ubuntu Server (7 containers)
cd ~/monitoring-server
bash setup-linux.sh
docker compose ps
bash scripts/test-alert.sh

# Add a server later
bash scripts/add-server.sh prod-2 10.0.0.13 server production

# Web UIs
https://grafana.lan
https://prometheus.lan
https://alertmanager.lan''')

h2('10. Security')
p('Only port 443 is open on the LAN; all other UI ports bind to 127.0.0.1. Nginx asks for basic auth and serves HTTPS. '
  'Exporter ports 9100/9113/9187 accept only the monitoring IP. Passwords are in OpenBao or git-ignored files — never in Git.')

doc = SimpleDocTemplate(os.path.join(OUT, 'Monitoring-Server-Report.pdf'), pagesize=A4,
                        leftMargin=18*mm, rightMargin=18*mm, topMargin=16*mm, bottomMargin=16*mm,
                        title='Monitoring Server Report', author='akshmodi0-cloud')
doc.build(story)
print('PDF written')

# ---- ZIP bundle (exclude .git and artifacts) --------------------------------
zip_path = os.path.join(OUT, 'monitoring-server.zip')
with zipfile.ZipFile(zip_path, 'w', zipfile.ZIP_DEFLATED) as z:
    for base, dirs, files in os.walk(ROOT):
        dirs[:] = [d for d in dirs if d != '.git']
        for f in files:
            fp = os.path.join(base, f)
            z.write(fp, os.path.relpath(fp, ROOT))
print('ZIP written:', zip_path, os.path.getsize(zip_path), 'bytes')

