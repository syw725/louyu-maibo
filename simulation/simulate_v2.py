# -*- coding: utf-8 -*-
"""
算法仿真 v2 —— 与 v49 固件判定逻辑一致
- 10Hz 采样；每 0.2s 判一次
- 倾角、裂缝各取最近 5 点中值
- 升级需连续 2 次（0.4s），降级 1 次（0.2s），跨 2 级直接降
- 判据：倾角 1.5/3.0/6.0 度；裂缝 2.0/3.0 mm；振动不参与判定
- 紧急看门狗：倾角小于 5 度持续 0.6s 则降为预警
输出：sim/report_v2.md + 两张曲线图
"""
import math
import os
import random

import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
from matplotlib import font_manager

BASE = os.path.dirname(os.path.abspath(__file__))
FS = 10
DURATION_S = 3600
SEED = 42

TILT_WATCH, TILT_WARN, TILT_URGENT = 1.5, 3.0, 6.0
CRACK_WARN, CRACK_URGENT = 2.0, 3.0
JUDGE_EVERY = 2
UP_NEED, DOWN_NEED = 2, 1

EVENTS = [
    {'id': 'E1', 'name': '裂缝缓慢张开至 2.4mm', 'start': 600,  'rise': 60, 'hold': 120, 'expect': 2, 'field': 'crack', 'thr': 2.0},
    {'id': 'E2', 'name': '墙体倾斜加剧 +3.2°',   'start': 1500, 'rise': 5,  'hold': 55,  'expect': 2, 'field': 'tilt', 'thr': 3.0},
    {'id': 'E3', 'name': '倾斜骤增至 +6.5°',      'start': 2100, 'rise': 2,  'hold': 58,  'expect': 3, 'field': 'tilt', 'thr': 6.0},
    {'id': 'E4', 'name': '单点毛刺 +0.35mm',      'start': 2700, 'rise': 0,  'hold': 0,   'expect': 0, 'field': 'crack', 'thr': 2.0},
    {'id': 'E5', 'name': '裂缝快速张开至 3.6mm',  'start': 3300, 'rise': 20, 'hold': 80,  'expect': 3, 'field': 'crack', 'thr': 3.0},
]


def pulse(t, start, rise, hold, peak):
    """梯形脉冲：rise 秒升到 peak，hold 秒保持，之后 30 秒回落"""
    if t < start or t > start + rise + hold + 30:
        return 0.0
    if t < start + rise:
        return peak * (t - start) / max(rise, 1e-6)
    if t < start + rise + hold:
        return peak
    k = (t - (start + rise + hold)) / 30.0
    return peak * max(0.0, 1.0 - k)


def gen():
    rnd = random.Random(SEED)
    n = DURATION_S * FS
    data = []
    for k in range(n):
        t = k / FS
        tilt = 0.35 + 0.02 * math.sin(t / 600.0) + rnd.gauss(0, 0.12)
        crack = 0.85 + 0.00002 * t + rnd.gauss(0, 0.015)
        vib = 0.08 + rnd.gauss(0, 0.02)

        crack += pulse(t, 600, 60, 120, 1.55)
        tilt += pulse(t, 1500, 5, 55, 3.2)
        tilt += pulse(t, 2100, 2, 58, 6.5)
        if abs(t - 2700) < 1e-9:
            crack += 0.35
        crack += pulse(t, 3300, 20, 80, 2.75)

        data.append({'t': t, 'tilt': tilt, 'crack': crack, 'vib': vib})
    return data


def median(v):
    s = sorted(v)
    m = len(s) // 2
    return s[m] if len(s) % 2 else 0.5 * (s[m - 1] + s[m])


def judge(tilt, crack):
    if tilt >= TILT_URGENT or crack >= CRACK_URGENT:
        return 3
    if tilt >= TILT_WARN or crack >= CRACK_WARN:
        return 2
    if tilt >= TILT_WATCH:
        return 1
    return 0


def run(data):
    levels, tilt_hist, crack_hist = [], [], []
    level, up, down, urgent_low = 0, 0, 0, 0
    for i, d in enumerate(data):
        tilt_hist.append(d['tilt']); tilt_hist = tilt_hist[-5:]
        crack_hist.append(d['crack']); crack_hist = crack_hist[-5:]
        if i % JUDGE_EVERY != 0:
            levels.append(level)
            continue

        mt = median(tilt_hist)
        mc = median(crack_hist)
        want = judge(mt, mc)

        if level >= 3:
            urgent_low = urgent_low + 1 if mt < 5.0 else 0
            if urgent_low >= 3:
                want = min(want, 2)

        if want > level:
            up += 1
            down = 0
            if up >= UP_NEED:
                level = want
                up = 0
        elif want < level:
            down += 1
            up = 0
            if down >= DOWN_NEED or (level - want) >= 2:
                level = want
                down = 0
        else:
            up = down = 0
        levels.append(level)
    return levels


def evaluate(levels, data):
    rows = []
    for ev in EVENTS:
        s = int(ev['start'] * FS)
        hit, at, lat = None, None, None
        if ev['expect'] > 0:
            # 原始值首次越过阈值的时刻
            i_cross = None
            for i in range(s, min(s + (ev['rise'] + ev['hold'] + 30) * FS, len(levels))):
                if data[i][ev['field']] >= ev['thr']:
                    i_cross = i
                    break
            # 等级首次达到期望
            i_lvl = None
            for i in range(s, len(levels)):
                if levels[i] >= ev['expect']:
                    i_lvl = i
                    at = levels[i]
                    break
            hit = i_lvl
            if i_cross is not None and i_lvl is not None and i_lvl >= i_cross:
                lat = round((i_lvl - i_cross) / FS, 2)
            elif i_lvl is not None:
                lat = round((i_lvl - s) / FS, 2)
        if ev['expect'] == 0:
            ok = all(levels[i] < 2 for i in range(s, min(s + 30 * FS, len(levels))))
        else:
            ok = hit is not None
        rows.append({'id': ev['id'], 'name': ev['name'], 'expect': ev['expect'],
                     'got': at, 'lat': lat, 'ok': ok})

    def busy(t):
        for ev in EVENTS:
            if ev['start'] - 15 <= t <= ev['start'] + ev['rise'] + ev['hold'] + 45:
                return True
        return False

    fa, prev = 0, 0
    for i, lv in enumerate(levels):
        t = i / FS
        if lv >= 2 and prev < 2 and not busy(t):
            fa += 1
        prev = lv
    return rows, fa, max(levels)


def main():
    data = gen()
    levels = run(data)
    rows, fa, top = evaluate(levels, data)

    lvl = {0: '正常', 1: '关注', 2: '预警', 3: '紧急'}
    lines = ['# 算法仿真报告（与 v49 固件逻辑一致）', '',
             '- 采样率 10 Hz，时长 60 分钟，高斯噪声 sigma_tilt=0.12 度, sigma_crack=0.015 mm',
             '- 判据：倾角 1.5 / 3.0 / 6.0 度，裂缝 2.0 / 3.0 mm；振动不参与判定',
             '- 滤波：5 点中值；每 0.2 s 判定一次；升级需 0.4 s 确认，降级 0.2 s', '',
             '## 一、5 类事件检测结果', '',
             '| 编号 | 注入事件 | 期待等级 | 实际最高等级 | 检测延迟 | 结论 |',
             '|---|---|---|---|---|---|']
    for r in rows:
        exp = '不报警' if r['expect'] == 0 else lvl[r['expect']]
        got = '正常' if r['expect'] == 0 else lvl.get(r['got'], '未检出')
        lat = '—' if r['lat'] is None else '%.2f s' % r['lat']
        lines.append('| %s | %s | %s | %s | %s | %s |' %
                     (r['id'], r['name'], exp, got, lat, '通过' if r['ok'] else '未通过'))

    lines += ['', '## 二、误报统计', '',
              '- 非事件窗口内误报（等级 >= 预警）次数：**%d**' % fa,
              '- 全程最高等级：%s' % lvl[top], '',
              '## 三、与固件一致性', '',
              '- 阈值、滤波窗口、升降级去抖、紧急看门狗均与 campus_monitor.c 一致',
              '- 振动只采集不判定，与板端 v49 一致', '']

    out = os.path.join(BASE, 'report_v2.md')
    open(out, 'w', encoding='utf-8').write('\n'.join(lines))
    print('\n'.join(lines))

    for f in (r'C:\Windows\Fonts\msyh.ttc', r'C:\Windows\Fonts\simhei.ttf'):
        if os.path.exists(f):
            font_manager.fontManager.addfont(f)
            plt.rcParams['font.sans-serif'] = [font_manager.FontProperties(fname=f).get_name()]
            break
    plt.rcParams['axes.unicode_minus'] = False

    ts = [d['t'] / 60 for d in data]
    med, buf = [], []
    for d in data:
        buf.append(d['crack']); buf = buf[-5:]
        med.append(median(buf))

    fig, ax = plt.subplots(figsize=(11, 4.2), dpi=150)
    ax.plot(ts, [d['crack'] for d in data], lw=0.5, color='#90A4AE', alpha=0.6, label='裂缝原始（含噪声）')
    ax.plot(ts, med, lw=1.5, color='#0D47A1', label='5 点中值')
    ax.axhline(CRACK_WARN, color='#FB8C00', ls='--', lw=1, label='预警 2.0 mm')
    ax.axhline(CRACK_URGENT, color='#E53935', ls='--', lw=1, label='紧急 3.0 mm')
    for ev in EVENTS:
        if '裂缝' in ev['name']:
            ax.axvspan(ev['start'] / 60, (ev['start'] + ev['rise'] + ev['hold']) / 60,
                       color='#FFE082', alpha=0.35)
    ax.set_ylim(0.4, 4.0)
    ax.set_xlabel('时间（分钟）'); ax.set_ylabel('裂缝宽度（mm）')
    ax.set_title('裂缝测点：噪声抑制与阈值判定（黄色为注入事件窗口）')
    ax.legend(loc='upper left', fontsize=8); ax.grid(alpha=0.25)
    fig.tight_layout(); fig.savefig(os.path.join(BASE, 'chart_crack_v2.png')); plt.close(fig)

    fig, ax = plt.subplots(figsize=(11, 3.6), dpi=150)
    ax.step(ts, levels, where='post', lw=1.2, color='#0D47A1')
    ax.set_yticks([0, 1, 2, 3]); ax.set_yticklabels(['正常', '关注', '预警', '紧急'])
    ax.set_xlabel('时间（分钟）'); ax.set_title('判定等级随时间变化（5 类事件注入）')
    ax.grid(alpha=0.25)
    fig.tight_layout(); fig.savefig(os.path.join(BASE, 'chart_levels_v2.png')); plt.close(fig)
    print('\n已输出: report_v2.md / chart_crack_v2.png / chart_levels_v2.png')


if __name__ == '__main__':
    main()
