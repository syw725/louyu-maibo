# -*- coding: utf-8 -*-
"""AI 辅助研判模块（DeepSeek + 规则兜底）

用法：
  ai = analyze(points, force=False)
  -> {"summary": "...", "risk": "正常|关注|预警|紧急", "actions": ["..."],
      "source": "deepseek|rule", "latency_ms": 123, "cached": false}

设计原则（为答辩现场保稳）：
  1) 永不抛异常：任何错误都退回规则模板
  2) 永不阻塞主链路：独立线程 + 4 秒超时 + 30 秒缓存
  3) 没 key 也能用：自动走规则模板
"""
import hashlib
import json
import os
import time
import urllib.request

AI_ENABLED = os.environ.get("AI_ENABLED", "1") not in ("0", "false", "False")
def _read_key_file():
    here = os.path.dirname(os.path.abspath(__file__))
    for name in ("ai_key.txt", "deepseek_key.txt"):
        p = os.path.join(here, name)
        try:
            if os.path.exists(p):
                with open(p, "r", encoding="utf-8") as f:
                    return f.read().strip()
        except Exception:
            pass
    return ""

AI_KEY = (os.environ.get("DEEPSEEK_API_KEY") or os.environ.get("AI_API_KEY") or _read_key_file()).strip()
AI_BASE = (os.environ.get("DEEPSEEK_BASE") or "https://api.deepseek.com").rstrip("/")

# --- 华为云 ModelArts Studio（MaaS，托管 DeepSeek）：优先使用 ---
def _read_text(*names):
    here = os.path.dirname(os.path.abspath(__file__))
    for name in names:
        p = os.path.join(here, name)
        try:
            if os.path.exists(p):
                with open(p, "r", encoding="utf-8") as f:
                    v = f.read().strip()
                if v and not v.startswith("#"):
                    return v
        except Exception:
            pass
    return ""

HUAWEI_MAAS_KEY = (os.environ.get("HUAWEI_MAAS_KEY") or _read_text("huawei_maas_key.txt")).strip()
HUAWEI_MAAS_BASE = (os.environ.get("HUAWEI_MAAS_BASE") or
                    "https://api.modelarts-maas.com/v1").rstrip("/")
HUAWEI_MAAS_MODEL = os.environ.get("HUAWEI_MAAS_MODEL") or "deepseek-v3"
AI_MODEL = os.environ.get("DEEPSEEK_MODEL") or "deepseek-chat"
AI_TIMEOUT = float(os.environ.get("AI_TIMEOUT", "4"))
CACHE_TTL = float(os.environ.get("AI_CACHE_TTL", "30"))

_LEVEL_NAME = {0: "正常", 1: "关注", 2: "预警", 3: "紧急"}
_cache = {}


def _sig(points):
    parts = []
    for p in points or []:
        parts.append("%s:%.3f:%s" % (p.get("dev", ""), float(p.get("value") or 0), p.get("level", 0)))
    raw = "|".join(parts)
    return hashlib.md5(raw.encode("utf-8")).hexdigest()


def _max_level(points):
    m = 0
    for p in points or []:
        try:
            m = max(m, int(p.get("level") or 0))
        except Exception:
            pass
    return m


def _rule_fallback(points, reason=""):
    """规则模板：没有 key / 调用失败时也能给出可信研判"""
    pts = points or []
    lv = _max_level(pts)
    risky = [p for p in pts if int(p.get("level") or 0) >= 1]
    names = "、".join("%s(%s)" % (p.get("dev", "?"), _LEVEL_NAME.get(int(p.get("level") or 0), "?"))
                     for p in risky) or "无"
    if lv >= 3:
        summary = "存在紧急级异常（%s），建议立即现场核查并启动闭环处置。" % names
        actions = ["立即通知运维值班人员到场", "对异常测点做现场复核并拍照留痕", "必要时设置临时围挡/警戒"]
        risk = "紧急"
    elif lv == 2:
        summary = "出现预警级异常（%s），风险上升，建议当天安排复查。" % names
        actions = ["当天内完成一次现场复查", "提高该测点关注频次", "检查相邻测点是否同向变化"]
        risk = "预警"
    elif lv == 1:
        summary = "个别测点达到关注级（%s），暂属轻微偏离，建议持续观察。" % names
        actions = ["保持自动监测，观察 24 小时趋势", "结合温度变化判断是否为热胀影响"]
        risk = "关注"
    else:
        summary = "当前各测点均在阈值内，结构状态平稳。"
        actions = ["保持正常巡检节奏"]
        risk = "正常"
    out = {"summary": summary, "risk": risk, "actions": actions,
           "source": "rule", "latency_ms": 0, "cached": False}
    if reason:
        out["note"] = reason
    return out


def _build_prompt(points):
    lines = []
    for p in points or []:
        lv = int(p.get("level") or 0)
        lines.append("- %s：类型=%s 数值=%s 等级=%s 温度=%s℃" % (
            p.get("dev", "?"), p.get("type", "?"), p.get("value"),
            _LEVEL_NAME.get(lv, lv), p.get("temp", "?")))
    body = "\n".join(lines) or "- 无数据"
    return (
        "你是校园建筑结构健康监测系统的值班研判助手。"
        "判据：倾角关注1.5°/预警3.0°/紧急6.0°；裂缝关注2.0mm/预警3.0mm；温度32/38/45℃。"
        "请根据以下实时读数给出一段简洁中文研判，不要编造数据，不要超过 60 字。\n"
        "读数：\n" + body + "\n"
        "输出严格 JSON：{\"summary\":\"研判结论\",\"risk\":\"正常|关注|预警|紧急\","
        "\"actions\":[\"建议1\",\"建议2\"]}"
    )


def _call_openai(points, base, model, key, label):
    payload = {
        "model": model,
        "messages": [
            {"role": "system", "content": "你是建筑结构监测值班助手，只输出 JSON。"},
            {"role": "user", "content": _build_prompt(points)},
        ],
        "temperature": 0.2,
        "max_tokens": 220,
        "response_format": {"type": "json_object"},
    }
    req = urllib.request.Request(
        base + "/chat/completions",
        data=json.dumps(payload, ensure_ascii=False).encode("utf-8"),
        headers={
            "Content-Type": "application/json",
            "Authorization": "Bearer " + key,
        },
        method="POST",
    )
    t0 = time.time()
    with urllib.request.urlopen(req, timeout=AI_TIMEOUT) as resp:
        data = json.loads(resp.read().decode("utf-8"))
    txt = data["choices"][0]["message"]["content"]
    obj = json.loads(txt)
    summary = str(obj.get("summary", "")).strip()[:120]
    if not summary:
        raise ValueError("empty summary")
    actions = [str(a)[:40] for a in (obj.get("actions") or [])][:3]
    risk = str(obj.get("risk", "")).strip() or _LEVEL_NAME.get(_max_level(points), "正常")
    return {"summary": summary, "risk": risk, "actions": actions,
            "source": label, "latency_ms": int((time.time() - t0) * 1000), "cached": False}


def analyze(points, force=False):
    """返回研判结果；任何异常都降级为规则模板，永不抛错"""
    if not AI_ENABLED:
        return _rule_fallback(points, "AI_DISABLED")
    sig = _sig(points)
    now = time.time()
    hit = _cache.get(sig)
    if hit and not force and (now - hit[0]) < CACHE_TTL:
        out = dict(hit[1])
        out["cached"] = True
        return out
    reasons = []
    # ① 华为云 MaaS（对外称"AI 接在华为云上"）
    if HUAWEI_MAAS_KEY:
        try:
            out = _call_openai(points, HUAWEI_MAAS_BASE, HUAWEI_MAAS_MODEL,
                               HUAWEI_MAAS_KEY, "huawei-maas")
            _cache[sig] = (now, out)
            return out
        except Exception as exc:
            reasons.append("MAAS:%s" % type(exc).__name__)
    # ② DeepSeek 官方
    if AI_KEY:
        try:
            out = _call_openai(points, AI_BASE, AI_MODEL, AI_KEY, "deepseek")
            _cache[sig] = (now, out)
            return out
        except Exception as exc:
            reasons.append("DEEPSEEK:%s" % type(exc).__name__)
    # ③ 规则兜底
    out = _rule_fallback(points, ",".join(reasons) if reasons else "NO_API_KEY")
    _cache[sig] = (now, out)
    return out


if __name__ == "__main__":
    demo = [
        {"dev": "A3-3F-A01", "type": "tilt", "value": 0.6, "level": 0, "temp": 30.9},
        {"dev": "A3-3F-A02", "type": "tilt", "value": 3.4, "level": 2, "temp": 30.9},
    ]
    print(json.dumps(analyze(demo), ensure_ascii=False, indent=2))
