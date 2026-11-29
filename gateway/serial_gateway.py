#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
serial_gateway.py —— 边缘网关：串口 JSON → HTTP 接口

作用：
  1. 监听串口（原链路）与 UDP（板端 WiFi 直传），解析 [PUB] topic {json} 或裸 JSON
  2. 按测点保存最新状态，并记录"最后一包来自哪个通道"
  3. 提供 HTTP 接口供手机 App 拉取，附带 link / link_age_s 字段

接口：
  GET /api/points   返回所有测点最新数据
  GET /api/health   健康检查
  GET /api/latest   返回最后一次原始报文（调试用）

用法：
  python serial_gateway.py --port COM5 --baud 115200 --http 8000
"""
import argparse
import json
import re
import socket
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

try:
    import serial  # pyserial
except ImportError:
    raise SystemExit('需要 pyserial：pip install pyserial')

# ---------------------------------------------------------------- 数据存储
LOCK = threading.Lock()
POINTS = {}          # dev_id -> dict
LAST_RAW = {'line': '', 'time': 0}
STATS = {'lines': 0, 'pub': 0, 'alarm': 0, 'start': time.time()}
REQ_COUNT = {'points': 0, 'last_client': ''}
LINK_TS = {'serial': 0.0, 'udp': 0.0}   # 每个通道最后一包的时间
UDP_COUNT = {'n': 0}

PUB_RE = re.compile(r'\[PUB\]\s+(\S+)\s+(\{.*\})\s*$')
ALARM_RE = re.compile(r'\[campus\]\s+ALARM\s+(\S+)\s+lv=(\d+)')


def parse_line(line: str, link: str = 'serial'):
    """解析一行输出（串口或 UDP），命中则更新 POINTS 与链路状态"""
    line = line.strip()
    if not line:
        return
    with LOCK:
        STATS['lines'] += 1
        if link in LINK_TS:
            LINK_TS[link] = time.time()

    m = PUB_RE.search(line)
    if m:
        topic, payload = m.group(1), m.group(2)
        try:
            data = json.loads(payload)
        except json.JSONDecodeError:
            return
        dev = data.get('dev') or topic
        with LOCK:
            POINTS[dev] = {
                'dev': dev,
                'topic': topic,
                'bldg': data.get('bldg', ''),
                'floor': data.get('floor', 0),
                'type': data.get('type', ''),
                'tilt': data.get('tilt', 0.0),
                'crack': data.get('crack', 0.0),
                'vib': data.get('vib', 0.0),
                'temp': data.get('temp', 0.0),
                'humi': data.get('humi', 0.0),
                'level': data.get('level', 0),
                'reason': data.get('reason', ''),
                'ts': time.time(),
            }
            STATS['pub'] += 1
        return

    m = ALARM_RE.search(line)
    if m:
        with LOCK:
            STATS['alarm'] += 1


def find_ch340():
    """自动探测 CH340/CH9102 等 USB 串口"""
    from serial.tools import list_ports
    ports = list(list_ports.comports())
    for p in ports:
        desc = (p.description or '') + ' ' + (p.hwid or '')
        if 'CH340' in desc or 'CH9102' in desc or '1A86' in desc.upper():
            return p.device
    for p in ports:
        if 'USB' in (p.description or '').upper():
            return p.device
    return None


def serial_reader(port: str, baud: int):
    ser = None
    buf = b''
    while ser is None:
        target = port
        if target in ('auto', '', None):
            target = find_ch340()
        if target is None:
            print('[gw] 未找到 USB 串口（板子 UART 线插了吗？）2 秒后重试...')
            time.sleep(2)
            continue
        try:
            ser = serial.Serial(target, baud, timeout=1)
            print(f'[gw] serial opened {target} @ {baud}')
        except Exception as e:
            print(f'[gw] 打开 {target} 失败: {e}，2 秒后重试')
            ser = None
            time.sleep(2)

    while True:
        try:
            chunk = ser.read(512)
        except Exception as e:
            print('[gw] serial read error:', e, '-> 重连中')
            try:
                ser.close()
            except Exception:
                pass
            ser = None
            while ser is None:
                target = find_ch340() or port
                try:
                    ser = serial.Serial(target, baud, timeout=1)
                    print(f'[gw] serial reopened {target}')
                except Exception:
                    ser = None
                    time.sleep(2)
            continue
        if not chunk:
            continue
        buf += chunk
        while b'\n' in buf:
            raw, buf = buf.split(b'\n', 1)
            line = raw.decode('utf-8', errors='replace').replace('\r', '')
            line = re.sub(r'\x1b\[[0-9;]*m', '', line)
            if line.strip():
                with LOCK:
                    LAST_RAW['line'] = line.strip()
                    LAST_RAW['time'] = time.time()
                parse_line(line, link='serial')


def udp_reader(port: int):
    """监听 UDP 报文（板端 WiFi 直传）。支持两种格式：
       1) [PUB] topic {json}
       2) 裸 JSON {"dev":...}
    """
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    try:
        sock.bind(('0.0.0.0', port))
    except OSError as e:
        print(f'[gw] UDP {port} 绑定失败: {e}（可能被占用），无线通道不可用')
        return
    print(f'[gw] UDP listening on 0.0.0.0:{port}（板端 WiFi 直传）')
    while True:
        try:
            data, addr = sock.recvfrom(4096)
        except Exception as e:
            print('[gw] UDP recv error:', e)
            time.sleep(0.5)
            continue
        text = data.decode('utf-8', errors='replace').strip()
        if not text:
            continue
        if not text.startswith('['):
            # 裸 JSON：补成与串口一致的格式，便于复用解析
            text = '[PUB] udp ' + text
        with LOCK:
            LAST_RAW['line'] = text
            LAST_RAW['time'] = time.time()
            UDP_COUNT['n'] += 1
            if UDP_COUNT['n'] % 10 == 1:
                print(f"[gw] udp packet #{UDP_COUNT['n']} from {addr[0]}")
        for one in text.splitlines():
            parse_line(one, link='udp')

# ---------------------------------------------------------------- HTTP 服务
class Handler(BaseHTTPRequestHandler):
    def _send(self, obj, code=200):
        body = json.dumps(obj, ensure_ascii=False).encode('utf-8')
        self.send_response(code)
        self.send_header('Content-Type', 'application/json; charset=utf-8')
        self.send_header('Access-Control-Allow-Origin', '*')
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path.startswith('/api/points'):
            with LOCK:
                REQ_COUNT['points'] += 1
                REQ_COUNT['last_client'] = self.client_address[0]
                if REQ_COUNT['points'] % 30 == 1:
                    print(f"[gw] /api/points hit #{REQ_COUNT['points']} from {self.client_address[0]}")
                pts = sorted(POINTS.values(), key=lambda p: (p['bldg'], p['floor'], p['dev']))
                uptime = int(time.time() - STATS['start'])
                stats = dict(STATS)
                now = time.time()
                udp_age = round(now - LINK_TS['udp'], 1) if LINK_TS['udp'] else -1
                ser_age = round(now - LINK_TS['serial'], 1) if LINK_TS['serial'] else -1
                if udp_age >= 0 and udp_age <= 3:
                    link_type, link_age = 'udp', udp_age
                elif ser_age >= 0 and ser_age <= 5:
                    link_type, link_age = 'serial', ser_age
                else:
                    link_type, link_age = '', -1
            max_level = max([p['level'] for p in pts], default=0)
            self._send({
                'code': 0,
                'updated': int(time.time()),
                'max_level': max_level,
                'points': pts,
                'link': link_type,
                'link_age_s': link_age,
                'stats': {'uptime_s': uptime, 'lines': stats['lines'],
                          'pub': stats['pub'], 'alarm': stats['alarm'],
                          'app_requests': REQ_COUNT['points'], 'last_client': REQ_COUNT['last_client']},
            })
        elif self.path.startswith('/api/health'):
            with LOCK:
                n = len(POINTS)
            with LOCK:
                now = time.time()
                ua = round(now - LINK_TS['udp'], 1) if LINK_TS['udp'] else -1
                sa = round(now - LINK_TS['serial'], 1) if LINK_TS['serial'] else -1
                if ua >= 0 and ua <= 3:
                    lt, la = 'udp', ua
                elif sa >= 0 and sa <= 5:
                    lt, la = 'serial', sa
                else:
                    lt, la = '', -1
                udp_n = UDP_COUNT['n']
            self._send({'code': 0, 'ok': True, 'points': n,
                        'link': lt, 'link_age_s': la, 'udp_packets': udp_n,
                        'serial_age_s': round(time.time() - LAST_RAW['time'], 1) if LAST_RAW['time'] else -1})
        elif self.path.startswith('/api/latest'):
            self._send({'code': 0, 'line': LAST_RAW['line'], 'age_s': round(time.time() - LAST_RAW['time'], 1) if LAST_RAW['time'] else -1})
        else:
            self._send({'code': 404, 'msg': 'not found'}, 404)

    def log_message(self, fmt, *args):
        pass   # 安静模式


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--serial', default='on', help='on 或 off（off=只收 UDP，不打开串口）')
    ap.add_argument('--port', default='auto', help='auto 或 COM5 等')
    ap.add_argument('--baud', type=int, default=115200)
    ap.add_argument('--http', type=int, default=8000)
    ap.add_argument('--udp', type=int, default=9000, help='UDP 监听端口，0 表示关闭')
    args = ap.parse_args()

    if str(args.serial).lower() in ('off', '0', 'false', 'no'):
        print('[gw] serial disabled by --serial off (wireless only)')
    else:
        t = threading.Thread(target=serial_reader, args=(args.port, args.baud), daemon=True)
        t.start()

    if args.udp:
        u = threading.Thread(target=udp_reader, args=(args.udp,), daemon=True)
        u.start()
    else:
        print('[gw] UDP 通道已关闭（--udp 0）')

    srv = ThreadingHTTPServer(('0.0.0.0', args.http), Handler)
    print(f'[gw] HTTP listening on http://0.0.0.0:{args.http}/api/points')
    srv.serve_forever()


if __name__ == '__main__':
    main()
