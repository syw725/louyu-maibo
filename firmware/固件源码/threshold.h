/**
 * threshold.h —— 结构健康监测阈值分级算法（可移植纯 C99）
 *
 * 同一份逻辑三处复用：
 *   1) RK2206 板端（LiteOS-M，采集后调用）
 *   2) PC 仿真验证（sim/simulate.py 是它的对照实现）
 *   3) 手机端 ThresholdService.ets（判据表一致）
 *
 * 算法：短窗平滑（10 点）→ 长窗趋势斜率（1 分钟）→ 三级分级 → 升降级去抖
 *
 * 关键设计（仿真验证得出）：
 *   裂缝"扩张速率"绝不能用短窗口算。10 秒窗口下，σ=0.015mm 的传感器噪声
 *   折算成 0.14mm/min 的速率噪声，比 0.1mm/min 的阈值还大 → 必然误报。
 *   因此速率用 THR_BUF=60 点（1 分钟）的趋势斜率，噪声降到 0.02mm/min 以下。
 */
#ifndef THRESHOLD_H
#define THRESHOLD_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* ---------------- 等级与阈值（与手机端 Constants.ets 一致） ---------------- */
typedef enum {
    THR_LV_NORMAL = 0,
    THR_LV_WATCH  = 1,
    THR_LV_WARN   = 2,
    THR_LV_URGENT = 3
} thr_level_t;

#define THR_TILT_WATCH        0.8f    /* 度 */
#define THR_TILT_WARN         1.5f
#define THR_TILT_URGENT       3.0f
#define THR_CRACK_WARN        2.0f    /* mm */
#define THR_CRACK_URGENT      3.0f
#define THR_CRACK_RATE_WARN   0.1f    /* mm/min */
#define THR_CRACK_RATE_URGENT 0.2f
#define THR_VIB_WARN          1.2f    /* g */
#define THR_VIB_URGENT        2.5f

#define THR_WIN   10   /* 短窗平滑：10 点 = 10 秒，抑制单点毛刺 */
#define THR_BUF   60   /* 趋势缓冲：60 点 = 1 分钟，用于算裂缝速率 */
#define THR_DB_UP    3 /* 连续 3 次命中才升级 */
#define THR_DB_DOWN  3 /* 连续 3 次未命中即降级（现场回正后可快速消失） */

/* ---------------- 数据结构 ---------------- */
typedef struct {
    float tilt;   /* 倾角，度 */
    float crack;  /* 裂缝宽度，mm */
    float vib;    /* 去重力振动加速度，g */
    float temp;   /* 温度，℃   —— 加分项：温湿度综合研判 */
    float humi;   /* 湿度，%RH */
} thr_sample_t;

typedef struct {
    thr_sample_t buf[THR_BUF];
    int   idx;        /* 环形缓冲写指针 */
    int   count;      /* 有效样本数（<= THR_BUF） */
    thr_level_t level;
    int         raw_level;   /* 未去抖的瞬时判定 *//* 去抖后的稳定等级 */
    int   up_cnt;
    int   down_cnt;
    float sm_crack;   /* 当前短窗平滑值（供上报/画图） */
    float sm_tilt;
    float sm_vib;
    float rate;       /* 当前裂缝速率 mm/min */
} thr_t;

/* ---------------- 接口 ---------------- */
void thr_init(thr_t *t);

/** 推入一个采样点（采样周期固定 1s，dt_sec 传 1.0f） */
void thr_push(thr_t *t, const thr_sample_t *s);

/** 当前稳定等级（已去抖，可直接驱动声光报警） */
thr_level_t thr_level(const thr_t *t);

/** 裂缝扩张速率，mm/min（1 分钟趋势斜率；缓冲未满返回 0） */
float thr_crack_rate(const thr_t *t, float dt_sec);

/** 强制设置等级（用于看门狗降级） */
void thr_force_level(thr_t *t, thr_level_t lv);

/** 本次采样的原始等级（未去抖），0..3 */
int thr_judge_raw(const thr_t *t, float dt_sec);

/** 命中原因（英文短句，用于串口日志 / MQTT reason 字段） */
const char *thr_reason(const thr_t *t, float dt_sec);

const char *thr_level_name(thr_level_t lv);

#ifdef __cplusplus
}
#endif
#endif /* THRESHOLD_H */
