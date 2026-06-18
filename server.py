#!/usr/bin/env python3
"""
实时系统监控 HTTP 服务
启动: python3 server.py
访问: http://[虚拟机IP]:9000
"""
import http.server
import json
import subprocess
import os
import time
import re

PORT = 9000
HOST = ''
BASE_DIR = os.path.dirname(os.path.abspath(__file__))

# ---- 数据采集 ----
def read_file(path):
    try:
        with open(path) as f:
            return f.read()
    except Exception:
        return ""

def get_cpu_usage():
    """两次采样 /proc/stat 算 CPU 使用率"""
    def sample():
        line = read_file('/proc/stat').split('\n')[0]
        parts = line.split()
        # user nice system idle iowait irq softirq steal
        nums = [int(x) for x in parts[1:9]]
        total = sum(nums)
        idle = nums[3] + nums[4]  # idle + iowait
        return total, idle
    t1, i1 = sample()
    time.sleep(0.25)
    t2, i2 = sample()
    if t2 - t1 > 0:
        return int(100 * ((t2 - t1) - (i2 - i1)) / (t2 - t1))
    return 0

def get_per_core():
    """各核心使用率"""
    def sample():
        result = {}
        for line in read_file('/proc/stat').split('\n'):
            if not line.startswith('cpu'):
                continue
            parts = line.split()
            name = parts[0]
            if name == 'cpu':
                continue
            nums = [int(x) for x in parts[1:9]]
            result[name] = (sum(nums), nums[3] + nums[4])
        return result
    s1 = sample()
    time.sleep(0.12)
    s2 = sample()
    cores = []
    for name in sorted(s1.keys(), key=lambda x: int(x[3:]) if x[3:].isdigit() else 0):
        if name not in s2:
            continue
        t1, i1 = s1[name]
        t2, i2 = s2[name]
        if t2 - t1 > 0:
            cores.append({'name': name, 'value': int(100 * ((t2-t1)-(i2-i1)) / (t2-t1))})
        else:
            cores.append({'name': name, 'value': 0})
    return cores

def get_memory():
    mem = read_file('/proc/meminfo')
    def val(key):
        m = re.search(rf'^{key}:\s+(\d+)', mem, re.M)
        return int(m.group(1)) if m else 0
    total = val('MemTotal')
    avail = val('MemAvailable')
    cached = val('Cached')
    buffers = val('Buffers')
    used = total - avail
    pct = int(100 * used / total) if total > 0 else 0
    swap_total = val('SwapTotal')
    swap_free = val('SwapFree')
    swap_used = swap_total - swap_free
    swap_pct = int(100 * swap_used / swap_total) if swap_total > 0 else 0
    return {
        'total_mb': total // 1024,
        'used_mb': used // 1024,
        'avail_mb': avail // 1024,
        'cache_mb': (cached + buffers) // 1024,
        'percent': pct,
        'swap_total_gb': round(swap_total / 1048576, 1),
        'swap_used_gb': round(swap_used / 1048576, 1),
        'swap_percent': swap_pct
    }

def get_load():
    parts = read_file('/proc/loadavg').split()
    return {
        'load1': float(parts[0]) if len(parts) > 0 else 0,
        'load5': float(parts[1]) if len(parts) > 1 else 0,
        'load15': float(parts[2]) if len(parts) > 2 else 0
    }

def get_disk():
    try:
        out = subprocess.check_output(['df', '-h'], text=True, timeout=3)
    except Exception:
        return []
    disks = []
    for line in out.split('\n')[1:]:
        parts = line.split()
        if len(parts) < 6:
            continue
        fs = parts[0]
        if fs.startswith('tmpfs') or fs.startswith('devtmpfs') or fs == 'overlay' or fs == 'none':
            continue
        pct = int(parts[4].replace('%', ''))
        disks.append({
            'fs': fs, 'mount': parts[5],
            'total': parts[1], 'used': parts[2], 'avail': parts[3],
            'percent': pct
        })
    return disks

def get_processes():
    try:
        out = subprocess.check_output(
            ['ps', 'aux', '--sort=-%cpu'],
            text=True, timeout=3
        )
    except Exception:
        return {'cpu': [], 'mem': []}
    lines = out.split('\n')[1:11]  # skip header, take top 10
    cpu_procs = []
    for line in lines:
        parts = line.split(maxsplit=10)
        if len(parts) < 11:
            continue
        cpu_procs.append({
            'pid': parts[1], 'cpu': parts[2], 'mem': parts[3],
            'cmd': parts[10][:50]
        })
    # mem top 10
    try:
        out2 = subprocess.check_output(
            ['ps', 'aux', '--sort=-%mem'],
            text=True, timeout=3
        )
    except Exception:
        out2 = out
    mem_procs = []
    for line in out2.split('\n')[1:11]:
        parts = line.split(maxsplit=10)
        if len(parts) < 11:
            continue
        mem_procs.append({
            'pid': parts[1], 'cpu': parts[2], 'mem': parts[3],
            'cmd': parts[10][:50]
        })
    return {'cpu': cpu_procs, 'mem': mem_procs}

def get_system_info():
    hostname = os.uname().nodename
    kernel = os.uname().release
    try:
        os_name = subprocess.check_output(
            ['grep', 'PRETTY_NAME', '/etc/os-release'],
            text=True, timeout=2
        ).split('"')[1]
    except Exception:
        os_name = 'Linux'
    cpu_model = 'Unknown'
    for line in read_file('/proc/cpuinfo').split('\n'):
        if 'model name' in line:
            cpu_model = line.split(':')[1].strip()
            break
    cores = read_file('/proc/cpuinfo').count('processor\t')
    uptime_str = read_file('/proc/uptime').split()[0]
    uptime_sec = int(float(uptime_str))
    h, m = divmod(uptime_sec, 3600)
    mi, s = divmod(m, 60)
    uptime_fmt = f'{h}小时 {mi}分钟' if h > 0 else f'{mi}分钟 {s}秒'
    return {
        'hostname': hostname, 'kernel': kernel, 'os': os_name,
        'cpu_model': cpu_model, 'cpu_cores': cores,
        'uptime': uptime_fmt
    }

def collect_all():
    cpu = get_cpu_usage()
    cores = get_per_core()
    mem = get_memory()
    load = get_load()
    disk = get_disk()
    procs = get_processes()
    sysinfo = get_system_info()
    return {
        'timestamp': time.strftime('%Y-%m-%d %H:%M:%S'),
        'cpu_usage': cpu,
        'cpu_cores': cores,
        'memory': mem,
        'load': load,
        'disks': disk,
        'processes': procs,
        'system': sysinfo
    }

# ---- HTTP 服务 ----
class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, format, *args):
        pass  # 静默日志

    def _send_json(self, data):
        body = json.dumps(data, ensure_ascii=False).encode('utf-8')
        self.send_response(200)
        self.send_header('Content-Type', 'application/json; charset=utf-8')
        self.send_header('Access-Control-Allow-Origin', '*')
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _send_html(self, path):
        try:
            with open(os.path.join(BASE_DIR, path), 'rb') as f:
                content = f.read()
        except FileNotFoundError:
            self.send_error(404)
            return
        self.send_response(200)
        self.send_header('Content-Type', 'text/html; charset=utf-8')
        self.send_header('Content-Length', str(len(content)))
        self.end_headers()
        self.wfile.write(content)

    def do_GET(self):
        if self.path == '/api/data':
            try:
                self._send_json(collect_all())
            except Exception as e:
                self._send_json({'error': str(e)})
        elif self.path == '/' or self.path == '/index.html':
            self._send_html('live_dashboard.html')
        else:
            self.send_error(404)

if __name__ == '__main__':
    print(f'  ⚡ 实时监控服务已启动')
    print(f'  打开浏览器访问: http://localhost:{PORT}')
    print(f'  按 Ctrl+C 停止')
    print()
    server = http.server.HTTPServer((HOST, PORT), Handler)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print('\n  已停止')
        server.shutdown()
