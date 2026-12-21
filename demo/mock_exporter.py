"""Mock node_exporter for the local Windows demo. Serves realistic /metrics."""
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

T0 = time.time()

class H(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        t = time.time() - T0
        out = []
        def add(name, help_text, typ, value, labels=""):
            out.append("# HELP %s %s" % (name, help_text))
            out.append("# TYPE %s %s" % (name, typ))
            out.append("%s%s %s" % (name, labels, value))

        inst = 'instance="127.0.0.1:9100",job="node",name="dell-prod-1",role="server"'
        add("node_cpu_seconds_total", "cpu seconds", "counter",
            1000 + t * 0.85, '{mode="idle",%s}' % inst)
        add("node_memory_MemAvailable_bytes", "available memory", "gauge",
            2_000_000_000, '{%s}' % inst)
        add("node_memory_MemTotal_bytes", "total memory", "gauge",
            4_000_000_000, '{%s}' % inst)
        add("node_filesystem_avail_bytes", "free bytes", "gauge",
            300_000_000_000, '{fstype="ext4",mountpoint="/data",%s}' % inst)
        add("node_filesystem_size_bytes", "size bytes", "gauge",
            400_000_000_000, '{fstype="ext4",mountpoint="/data",%s}' % inst)
        add("node_network_receive_bytes_total", "rx bytes", "counter",
            1_000_000 + t * 100_000, '{device="eth0",%s}' % inst)
        add("node_network_transmit_bytes_total", "tx bytes", "counter",
            500_000 + t * 60_000, '{device="eth0",%s}' % inst)
        add("node_network_speed_bytes", "link speed", "gauge",
            1_000_000_000, '{device="eth0",%s}' % inst)
        add("node_network_receive_errs_total", "rx errors", "counter", 0, '{%s}' % inst)
        add("node_network_transmit_errs_total", "tx errors", "counter", 0, '{%s}' % inst)
        add("node_disk_read_time_seconds_total", "read time", "counter",
            100 + t * 0.001, '{device="sda",%s}' % inst)
        add("node_disk_reads_completed_total", "reads", "counter",
            1000 + t * 0.1, '{device="sda",%s}' % inst)
        add("node_disk_write_time_seconds_total", "write time", "counter",
            200 + t * 0.002, '{device="sda",%s}' % inst)
        add("node_disk_writes_completed_total", "writes", "counter",
            900 + t * 0.1, '{device="sda",%s}' % inst)
        add("nginx_5xx_total", "5xx from logs", "counter", 5, '{job="promtail"}')
        add("upload_bytes_total", "bytes uploaded", "counter",
            1_000_000 + t * 50_000, '{job="uploads"}')
        add("upload_requests_total", "uploads", "counter",
            100 + t * 5, '{status="success",job="uploads"}')
        add("upload_requests_total", "uploads", "counter",
            2 + t * 0.01, '{status="failed",job="uploads"}')

        # Nginx proxy identity + direction: client -> proxy -> backend
        add("nginx_http_requests_total", "nginx requests", "counter",
            1000 + t * 20,
            '{instance="proxy-1:9113",job="nginx",name="proxy-1",role="proxy",vip="10.0.0.100"}')
        add("nginx_http_requests_total", "nginx requests", "counter",
            700 + t * 15,
            '{instance="proxy-2:9113",job="nginx",name="proxy-2",role="proxy",vip="10.0.0.100"}')
        add("nginx_up", "proxy alive", "gauge", 1,
            '{instance="proxy-1:9113",job="nginx",name="proxy-1",role="proxy",vip="10.0.0.100"}')
        add("nginx_up", "proxy alive", "gauge", 1,
            '{instance="proxy-2:9113",job="nginx",name="proxy-2",role="proxy",vip="10.0.0.100"}')
        add("nginx_upstream_bytes_total", "bytes to backend", "counter",
            1_000_000_000 + t * 20_000,
            '{proxy="proxy-1",backend="dell-storage",name="proxy-1",role="proxy"}')
        add("nginx_upstream_bytes_total", "bytes to backend", "counter",
            500_000_000 + t * 10_000,
            '{proxy="proxy-2",backend="dell-prod-1",name="proxy-2",role="proxy"}')

        body = "\n".join(out) + "\n"
        self.send_response(200)
        self.send_header("Content-Type", "text/plain; version=0.0.4")
        self.end_headers()
        self.wfile.write(body.encode())

ThreadingHTTPServer(("127.0.0.1", 9100), H).serve_forever()
