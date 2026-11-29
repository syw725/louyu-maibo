# -*- coding: utf-8 -*-
"""
校园建筑监测 —— 华为云 IoTDA 桥接器

作用（两条线同时干）：
  1. 读本地网关 serial_gateway 的 /api/points，通过 MQTT 真实上报到华为云 IoTDA；
  2. 在本机开一个 HTTP 接口（8080），给 DevEco 模拟器里的 App 供数。

特点：
  - 网关没开 / 没接硬件时，自动用模拟数据顶上（可在下方关闭），方便先验证上云；
  - 只用一个第三方库 paho-mqtt，其余全是 Python 自带库。

运行：python iotda_bridge.py
"""

import json
import time
import uuid
import hmac
import hashlib
import random
import threading
import urllib.request
import urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import paho.mqtt.client as mqtt

# ===================== 配置区（朋友电脑上一般不用改） =====================

PRODUCT_ID = "6af082f77f2e6c302fab87c7"
DEVICE_SECRET = "12345678"

# 设备接入地址（控制台实例详情里的“设备接入”地址）
IOTDA_HOST = "1e253784d0.st1.iotda-device.cn-north-4.myhuaweicloud.com"
IOTDA_PORT = 1883

# 本地网关 serial_gateway 的地址
GATEWAY_URL = "http://127.0.0.1:8000/api/points"

# 本桥接器给 App 开的 HTTP 端口
LOCAL_HTTP_PORT = 8000

# 读不到网关时，是否允许用模拟数据顶上（True=允许；现场接了真实网关可保持 True，会自动优先用真实数据）
ALLOW_MOCK = True

# 上报 / 轮询周期（秒）
TICK_SECONDS = 2

# 汇总设备（专供"云端读回"使用，避免和上面的测点设备抢连接）
# 单设备模式：True = 只用 device_agg 上报（3 个测点合成一条消息，省额度、控制台干净）
AGG_ONLY = False

AGG_NODE = "device_agg"
AGG_SECRET = "12345678"

# 板端测点 dev 名称里的关键字 -> IoTDA 设备标识码
# 完整设备 ID = 产品ID_标识码
DEVICE_TABLE = [
    {"node": "device_a01", "match": "A01"},
    {"node": "device_a02", "match": "A02"},
    {"node": "device_c01", "match": "C01"},
]


def full_device_id(node):
    return PRODUCT_ID + "_" + node


def build_auth(node):
    """按 IoTDA 规则生成 MQTT 鉴权三元组。"""
    dev_id = full_device_id(node)
    timestamp = time.strftime("%Y%m%d%H", time.gmtime())  # UTC，YYYYMMDDHH
    client_id = dev_id + "_0_0_" + timestamp
    username = dev_id
    # 以时间戳为密钥、以设备密钥为内容做 HMAC-SHA256
    password = hmac.new(timestamp.encode("utf-8"),
                        DEVICE_SECRET.encode("utf-8"),
                        hashlib.sha256).hexdigest()
    return client_id, username, password


class DeviceClient:
    """一个 IoTDA 设备对应一个 MQTT 客户端。"""

    def __init__(self, node):
        self.node = node
        self.dev_id = full_device_id(node)
        self.connected = False
        self.last_publish = 0
        self.publish_count = 0
        client_id, username, password = build_auth(node)
        self.client = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2, client_id=client_id)
        self.client.username_pw_set(username, password)
        self.client.on_connect = self._on_connect
        self.client.on_disconnect = self._on_disconnect
        self.client.on_message = self._on_shadow
        self.client.reconnect_delay_set(min_delay=1, max_delay=30)

    def start(self):
        try:
            self.client.connect(IOTDA_HOST, IOTDA_PORT, keepalive=60)
        except Exception as exc:  # 连不上时后台会自动重连，不影响其它设备
            print("[%s] 首次连接失败：%s" % (self.node, exc))
        self.client.loop_start()

    def _on_connect(self, client, userdata, flags, reason_code, properties=None):
        self.connected = (reason_code == 0)
        print("[%s] MQTT 连接结果：%s" % (self.node, reason_code))
        if self.connected:
            try:
                self.subscribe_shadow()
            except Exception:
                pass

    def _on_disconnect(self, client, userdata, flags, reason_code, properties=None):
        self.connected = False
        print("[%s] MQTT 断开（reason=%s），将自动重连" % (self.node, reason_code))

    def _on_shadow(self, client, userdata, msg):
        try:
            raw = msg.payload.decode("utf-8", "replace")
            data = json.loads(raw)
            if isinstance(data, str):
                data = json.loads(data)
            shadow = (data.get("shadow") or [{}])[0]
            props = ((shadow.get("reported") or {}).get("properties")) or {}
            if not props:
                return
            print("[%s] 影子收到 v=%s" % (self.node, shadow.get("version")))
            with STATE_LOCK:
                CLOUD_SHADOW[self.node] = {
                    "props": props,
                    "version": shadow.get("version", 0),
                    "ts": time.time(),
                }
        except Exception as exc:
            print("[%s] 影子解析失败：%s" % (self.node, exc))

    def subscribe_shadow(self):
        """通配订阅自己设备的影子响应（已验证可用），避免固定 request_id 被去重。"""
        topic = "$oc/devices/%s/sys/shadow/get/response/#" % self.dev_id
        try:
            self.client.subscribe(topic, qos=1)
            print("[%s] 已订阅云端影子响应" % self.node)
        except Exception as exc:
            print("[%s] 订阅影子失败：%s" % (self.node, exc))

    def poll_shadow(self):
        if not self.connected:
            return
        rid = uuid.uuid4().hex[:8]
        topic = "$oc/devices/%s/sys/shadow/get/request_id=%s" % (self.dev_id, rid)
        try:
            self.client.publish(topic, json.dumps({"service_id": "monitor"}), qos=0)
        except Exception:
            pass

    def publish_properties(self, point):
        if not self.connected:
            return False
        with STATE_LOCK:
            LAST_PUB[self.node] = {"props": dict(point), "ts": time.time()}
        topic = "$oc/devices/%s/sys/properties/report" % self.dev_id
        payload = {
            "services": [{
                "service_id": "monitor",
                "properties": {
                    "dev": point.get("dev"),
                    "tilt": point.get("tilt", 0.0),
                    "crack": point.get("crack", 0.0),
                    "vib": point.get("vib", 0.0),
                    "temp": point.get("temp", 0.0),
                    "humi": point.get("humi", 0.0),
                    "level": point.get("level", 0),
                },
                "event_time": time.strftime("%Y%m%dT%H%M%SZ", time.gmtime())
            }]
        }
        info = self.client.publish(topic, json.dumps(payload), qos=1)
        try:
            info.wait_for_publish(timeout=3)
        except Exception as exc:
            print("[%s] 发布超时：%s" % (self.node, exc))
        ok = info.is_published()
        if not ok:
            print("[%s] 发布失败 rc=%s（topic=%s）" % (self.node, info.rc, topic))
        self.last_publish = time.time()
        self.publish_count += 1
        if self.publish_count % 20 == 1:
            print("[%s] 已成功上报 %d 次  rc=%s" % (self.node, self.publish_count, info.rc))
        return ok


class AggClient:
    """device_agg：把三个测点汇总成一条属性上报，供云端读回服务读取。"""

    def __init__(self):
        self.node = AGG_NODE
        self.connected = False
        self.publish_count = 0
        ts = time.strftime("%Y%m%d%H", time.gmtime())
        dev_id = PRODUCT_ID + "_" + AGG_NODE
        password = hmac.new(ts.encode("utf-8"),
                            AGG_SECRET.encode("utf-8"),
                            hashlib.sha256).hexdigest()
        self.client = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2,
                                  client_id=dev_id + "_0_0_" + ts)
        self.client.username_pw_set(dev_id, password)
        self.client.on_connect = self._on_connect
        self.client.on_disconnect = self._on_disconnect
        self.client.on_message = self._on_shadow
        self.client.reconnect_delay_set(min_delay=1, max_delay=30)
        self.dev_id = dev_id

    def _on_connect(self, c, u, f, rc, props=None):
        self.connected = (rc == 0)
        print("[agg] 连接结果：%s" % rc)
        if self.connected:
            try:
                c.subscribe("$oc/devices/%s/sys/shadow/get/response/#" % self.dev_id, qos=1)
                print("[agg] 已订阅云端影子响应")
            except Exception:
                pass

    def _on_shadow(self, c, u, msg):
        try:
            raw = msg.payload.decode("utf-8", "replace")
            data = json.loads(raw)
            if isinstance(data, str):
                data = json.loads(data)
            shadow = (data.get("shadow") or [{}])[0]
            props = ((shadow.get("reported") or {}).get("properties")) or {}
            if not props:
                return
            with STATE_LOCK:
                CLOUD_SHADOW[self.node] = {"props": props,
                                           "version": shadow.get("version", 0),
                                           "ts": time.time()}
        except Exception as exc:
            print("[agg] 影子解析失败：%s" % exc)

    def poll_shadow(self):
        if not self.connected:
            return
        rid = uuid.uuid4().hex[:8]
        topic = "$oc/devices/%s/sys/shadow/get/request_id=%s" % (self.dev_id, rid)
        try:
            self.client.publish(topic, json.dumps({"service_id": "monitor"}), qos=0)
        except Exception:
            pass

    def _on_disconnect(self, c, u, f, rc, props=None):
        self.connected = False

    def start(self):
        try:
            self.client.connect(IOTDA_HOST, IOTDA_PORT, keepalive=60)
        except Exception as exc:
            print("[agg] 首次连接失败：%s" % exc)
        self.client.loop_start()

    def publish(self, points):
        if not self.connected or not points:
            return False
        props = {"temp": 0.0, "humi": 0.0}
        for p in points:
            dev = p.get("dev", "")
            if "A01" in dev:
                props["a01_tilt"] = p.get("tilt", 0.0)
                props["a01_vib"] = p.get("vib", 0.0)
                props["a01_level"] = p.get("level", 0)
                props["temp"] = p.get("temp", 0.0)
                props["humi"] = p.get("humi", 0.0)
            elif "A02" in dev:
                props["a02_tilt"] = p.get("tilt", 0.0)
                props["a02_level"] = p.get("level", 0)
            elif "C01" in dev:
                props["c01_crack"] = p.get("crack", 0.0)
                props["c01_level"] = p.get("level", 0)
        props["up_ts"] = int(time.time())
        topic = "$oc/devices/%s/sys/properties/report" % self.dev_id
        payload = {"services": [{
            "service_id": "monitor",
            "properties": props,
            "event_time": time.strftime("%Y%m%dT%H%M%SZ", time.gmtime()),
        }]}
        info = self.client.publish(topic, json.dumps(payload), qos=1)
        try:
            info.wait_for_publish(timeout=3)
        except Exception:
            pass
        self.publish_count += 1
        if self.publish_count % 20 == 1:
            print("[agg] 汇总上报 %d 次  rc=%s" % (self.publish_count, info.rc))
        return info.is_published()


def match_device(dev_name):
    """根据板端 dev 名称找到对应的设备节点。"""
    for item in DEVICE_TABLE:
        if item["match"] in dev_name:
            return item["node"]
    return None


def read_gateway_points():
    """读网关，成功返回测点列表，失败返回 None。"""
    # 注意：若本地 8000 是本桥接器自己，读到的会是自身数据（自环），下面用 data_source 判断规避
    try:
        with urllib.request.urlopen(GATEWAY_URL, timeout=3) as resp:
            data = json.loads(resp.read().decode("utf-8"))
        if data.get("code") == 0 and isinstance(data.get("points"), list):
            # 自环判断：本桥接器返回的 link 是 mock/空，网关返回 udp/serial
            if data.get("link") in ("mock",):
                return None
            pts = data["points"]
            # 网关在跑但板子没数据时返回空列表，视为无数据，回退模拟
            return pts if isinstance(pts, list) and len(pts) > 0 else None
    except Exception:
        return None
    return None


def make_mock_points(tick):
    """网关不可用时生成 3 个模拟测点，结构与网关一致。"""
    wave = (tick % 60) / 60.0
    base_tilt = 1.2 + 0.9 * abs(__import__("math").sin(wave * 6.28))
    temp = 30.0 + 3.0 * abs(__import__("math").sin(wave * 3.14))
    now = time.time()

    def jitter(v):
        return round(v + random.uniform(-0.05, 0.05), 3)

    tilt1 = jitter(base_tilt)
    return [
        {
            "dev": "A3-3F-A01", "type": "tilt",
            "tilt": tilt1, "crack": 0.0,
            "vib": jitter(0.05 + base_tilt * 0.02),
            "temp": round(temp, 1), "humi": round(45 + 5 * wave, 1),
            "level": 1 if tilt1 >= 1.5 else 0, "ts": now,
        },
        {
            "dev": "A3-3F-A02", "type": "tilt",
            "tilt": jitter(base_tilt * 0.8), "crack": 0.0,
            "vib": 0.0, "temp": 0.0, "humi": 0.0,
            "level": 0, "ts": now,
        },
        {
            "dev": "A3-3F-C01", "type": "crack",
            "tilt": 0.0, "crack": jitter(1.5 + base_tilt * 0.5),
            "vib": 0.0, "temp": 0.0, "humi": 0.0,
            "level": 0, "ts": now,
        },
    ]


# ===================== 共享状态（HTTP 线程与主线程之间） =====================

STATE_LOCK = threading.Lock()
STATE = {
    "points": [],
    "data_source": "starting",   # gateway / mock / none
    "link": "",
    "updated_at": 0.0,
}


class HttpHandler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass  # 安静点，不打印每次请求

    def _send(self, obj, code=200):
        body = json.dumps(obj, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path.startswith("/api/points"):
            with STATE_LOCK:
                self._send({
                    "code": 0,
                    "points": STATE["points"],
                    "link": STATE["link"],
                    "link_age_s": round(time.time() - STATE["updated_at"], 1) if STATE["updated_at"] else -1,
                    "data_source": STATE["data_source"],
                })
        elif self.path.startswith("/api/health"):
            with STATE_LOCK:
                self._send({
                    "code": 0,
                    "data_source": STATE["data_source"],
                    "updated_at": STATE["updated_at"],
                    "devices": [
                        {
                            "node": c.node,
                            "connected": c.connected,
                            "published": c.publish_count,
                        }
                        for c in BRIDGE_CLIENTS
                    ],
                })
        else:
            self._send({"code": 404, "msg": "not found"}, code=404)


def port_taken_by_gateway():
    """探测 8000 是否已被真网关（serial_gateway）占用。
    网关的 /api/health 有 udp_packets 字段；桥接器自身没有。"""
    try:
        with urllib.request.urlopen("http://127.0.0.1:%d/api/health" % LOCAL_HTTP_PORT, timeout=2) as resp:
            data = json.loads(resp.read().decode("utf-8"))
        return "udp_packets" in data
    except Exception:
        return False

BRIDGE_CLIENTS = []

# ---- 云端影子缓存（桥接器把自己的数据从云端读回来，供 App 显示"云链路"） ----
CLOUD_SHADOW = {}
LAST_PUB = {}        # 最近一次上报的属性快照（影子读回延迟时兜底）          # node -> {"props": {...}, "version": int, "ts": float}
CLOUD_HTTP_PORT = 8081
SHADOW_RID = "bridge-reader"


DEV_LABEL = {"device_a01": "A3-3F-A01", "device_a02": "A3-3F-A02", "device_c01": "A3-3F-C01"}


def cloud_points_from_agg(item):
    """从 device_agg 的汇总属性拆出 3 个测点。"""
    p = item["props"]
    ts = item["ts"]
    age = round(time.time() - ts, 1)
    base = {"bldg": "Bldg3", "floor": 3, "vib": 0.0, "crack": 0.0, "tilt": 0.0,
            "temp": float(p.get("temp", 0.0)), "humi": float(p.get("humi", 0.0)),
            "ts": ts, "shadow_version": item["version"], "shadow_age_s": age}
    return [
        dict(base, dev="A3-3F-A01", type="tilt",
             tilt=float(p.get("a01_tilt", 0.0)), vib=float(p.get("a01_vib", 0.0)),
             level=int(p.get("a01_level", 0))),
        dict(base, dev="A3-3F-A02", type="tilt",
             tilt=float(p.get("a02_tilt", 0.0)), level=int(p.get("a02_level", 0))),
        dict(base, dev="A3-3F-C01", type="crack",
             crack=float(p.get("c01_crack", 0.0)), level=int(p.get("c01_level", 0))),
    ]


def cloud_points():
    """把从云端读回来的影子组装成 3 个测点。"""
    now = time.time()
    with STATE_LOCK:
        snap = {k: dict(v) for k, v in CLOUD_SHADOW.items()}
    agg = snap.get(AGG_NODE)
    if AGG_ONLY and agg:
        return cloud_points_from_agg(agg)
    out = []
    mapping = [("device_a01", "A3-3F-A01", "tilt"),
               ("device_a02", "A3-3F-A02", "tilt"),
               ("device_c01", "A3-3F-C01", "crack")]
    for node, dev, typ in mapping:
        item = snap.get(node)
        if (not item) or (now - item["ts"] > 8):
            with STATE_LOCK:
                fb = LAST_PUB.get(node)
            if fb:
                item = {"props": fb["props"], "version": 0, "ts": fb["ts"]}
        if not item:
            continue
        p = item["props"]
        out.append({
            "dev": dev, "bldg": "Bldg3", "floor": 3, "type": typ,
            "tilt": float(p.get("tilt", 0.0)) if typ == "tilt" else 0.0,
            "crack": float(p.get("crack", 0.0)) if typ == "crack" else 0.0,
            "vib": float(p.get("vib", 0.0)),
            "temp": float(p.get("temp", 0.0)),
            "humi": float(p.get("humi", 0.0)),
            "level": int(p.get("level", 0)),
            "ts": item["ts"],
            "shadow_version": item["version"],
            "shadow_age_s": round(now - item["ts"], 1),
        })
    if not out and agg:
        return cloud_points_from_agg(agg)
    return out


class CloudShadowHandler(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def _send(self, obj, code=200):
        body = json.dumps(obj, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _serve_ai(self):
        """AI 研判：任何失败都返回空结构，绝不 500"""
        try:
            import ai_advisor
            raw = cloud_points()
            pts = []
            for p in raw:
                t = p.get("type")
                if t == "tilt":
                    v = p.get("tilt")
                elif t == "crack":
                    v = p.get("crack")
                elif t == "acceleration" or t == "vibration":
                    v = p.get("vib")
                else:
                    v = p.get("temp")
                pts.append({"dev": p.get("dev"), "type": t, "value": v,
                            "level": p.get("level"), "temp": p.get("temp")})
            ai = ai_advisor.analyze(pts)
        except Exception as exc:
            ai = {"summary": "", "risk": "", "actions": [], "source": "error",
                  "note": str(exc)[:80]}
        self._send({"code": 0, "updated": int(time.time()), "ai": ai})

    def do_GET(self):
        if self.path.startswith("/api/ai"):
            self._serve_ai()
            return
        if self.path.startswith("/api/points"):
            pts = cloud_points()
            age = min([p["shadow_age_s"] for p in pts], default=-1)
            self._send({"code": 0, "updated": int(time.time()), "link": "cloud",
                        "data_source": "huaweicloud-iotda-shadow",
                        "shadow_age_s": age,
                        "stale": (age < 0 or age > 8),
                        "points": pts})
        elif self.path.startswith("/api/health"):
            with STATE_LOCK:
                nodes = [{"node": k, "dev": DEV_LABEL.get(k, k),
                          "version": v["version"],
                          "age_s": round(time.time() - v["ts"], 1)}
                         for k, v in CLOUD_SHADOW.items()]
            self._send({"code": 0, "ok": True, "source": "huaweicloud-iotda-shadow",
                        "http_port": CLOUD_HTTP_PORT, "nodes": nodes})
        else:
            self._send({"code": 404}, 404)


def main():
    print("正在为 3 个设备建立 MQTT 连接 ...")
    if AGG_ONLY:
        print("单设备模式：只连 device_agg（3 个测点合成一条消息）")
    else:
        for item in DEVICE_TABLE:
            client = DeviceClient(item["node"])
            client.start()
            BRIDGE_CLIENTS.append(client)

    agg = AggClient()
    agg.start()

    if port_taken_by_gateway():
        print("端口 %d 已被真网关占用 -> 不启动本地供数，App 直接连网关；本程序只负责上云" % LOCAL_HTTP_PORT)
    else:
        try:
            server = ThreadingHTTPServer(("0.0.0.0", LOCAL_HTTP_PORT), HttpHandler)
            threading.Thread(target=server.serve_forever, daemon=True).start()
            print("本地 HTTP 已启动：http://127.0.0.1:%d/api/points" % LOCAL_HTTP_PORT)
            print("健康检查：http://127.0.0.1:%d/api/health" % LOCAL_HTTP_PORT)
        except OSError as exc:
            print("端口 %d 绑定失败（%s），跳过本地供数；App 可直接连网关 8000" % (LOCAL_HTTP_PORT, exc))
    print("按 Ctrl+C 停止。\n")

    # 云链路接口（App 用）：把云端影子读回来再供数
    try:
        cloud_server = ThreadingHTTPServer(("0.0.0.0", CLOUD_HTTP_PORT), CloudShadowHandler)
        threading.Thread(target=cloud_server.serve_forever, daemon=True).start()
        print("云链路接口已启动：http://127.0.0.1:%d/api/points（App 用）" % CLOUD_HTTP_PORT)
        print("AI 研判接口：http://127.0.0.1:%d/api/ai" % CLOUD_HTTP_PORT)
    except OSError as exc:
        print("云链路端口 %d 启动失败：%s" % (CLOUD_HTTP_PORT, exc))

    tick = 0
    while True:
        points = read_gateway_points()
        upstream_link = "udp"
        if points is not None:
            source = "gateway"
        elif ALLOW_MOCK:
            points = make_mock_points(tick)
            source = "mock"
        else:
            points = None
            source = "none"

        if points:
            # 逐个测点上报到对应设备
            if not AGG_ONLY:
                for point in points:
                    node = match_device(point.get("dev", ""))
                    if node is None:
                        continue
                    target = next((c for c in BRIDGE_CLIENTS if c.node == node), None)
                    if target is not None:
                        target.publish_properties(point)

            agg.publish(points)

            with STATE_LOCK:
                STATE["points"] = points
                STATE["data_source"] = source
                STATE["link"] = upstream_link if source == "gateway" else "mock"
                STATE["updated_at"] = time.time()

            online = ((1 if agg.connected else 0) if AGG_ONLY
                      else sum(1 for c in BRIDGE_CLIENTS if c.connected) + (1 if agg.connected else 0))
            total = 1 if AGG_ONLY else len(BRIDGE_CLIENTS) + 1
            print("第%3d 轮 来源=%s 测点数=%d 云端在线设备=%d/%d"
                  % (tick, source, len(points), online, total))

        # 每 2 轮读一次云端影子（约 2 秒），验证数据确实往返了云端
        if True:  # 每轮都读影子（2 秒一次）
            try:
                agg.poll_shadow()
            except Exception:
                pass
            if not AGG_ONLY:
                for c in BRIDGE_CLIENTS:
                    try:
                        c.poll_shadow()
                    except Exception:
                        pass

        tick += 1
        time.sleep(TICK_SECONDS)


if __name__ == "__main__":
    main()