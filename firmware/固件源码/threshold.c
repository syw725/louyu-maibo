/**
 * threshold.c —— 阈值分级算法实现（纯 C99，无动态内存，RAM 占用 < 1.3KB）
 */
#include "threshold.h"

/* ---------------- 环形缓冲工具 ---------------- */

/** 取缓冲区中第 k 老（0 = 最老）的样本 */
static const thr_sample_t *at(const thr_t *t, int k)
{
    int start;

    if (t->count < THR_BUF) {
        return &t->buf[k];               /* 未满：物理顺序即时间顺序 */
    }
    start = t->idx;                      /* 满：idx 指向最老样本 */
    return &t->buf[(start + k) % THR_BUF];
}

/** 对区间 [from, from+len) 求均值 */
static void block_mean(const thr_t *t, int from, int len,
                       float *tilt, float *crack, float *vib,
                       float *temp, float *humi)
{
    int i;
    float st = 0.0f, sc = 0.0f, sv = 0.0f, ste = 0.0f, sh = 0.0f;

    if (len <= 0) {
        *tilt = *crack = *vib = *temp = *humi = 0.0f;
        return;
    }
    for (i = 0; i < len; i++) {
        const thr_sample_t *s = at(t, from + i);
        st  += s->tilt;
        sc  += s->crack;
        sv  += s->vib;
        ste += s->temp;
        sh  += s->humi;
    }
    *tilt = st / (float)len;
    *crack = sc / (float)len;
    *vib = sv / (float)len;
    *temp = ste / (float)len;
    *humi = sh / (float)len;
}

/** 短窗平滑值（最近 THR_WIN 点） */
static void last_win_mean(const thr_t *t, float *tilt, float *crack,
                          float *vib, float *temp, float *humi)
{
    int len = (t->count < THR_WIN) ? t->count : THR_WIN;
    int from = t->count - len;
    block_mean(t, from, len, tilt, crack, vib, temp, humi);
}

/* ---------------- 接口实现 ---------------- */

void thr_init(thr_t *t)
{
    int i;

    if (t == 0) {
        return;
    }
    for (i = 0; i < THR_BUF; i++) {
        t->buf[i].tilt = 0.0f;
        t->buf[i].crack = 0.0f;
        t->buf[i].vib = 0.0f;
        t->buf[i].temp = 0.0f;
        t->buf[i].humi = 0.0f;
    }
    t->idx = 0;
    t->count = 0;
    t->level = THR_LV_NORMAL;
    t->up_cnt = 0;
    t->down_cnt = 0;
    t->sm_crack = 0.0f;
    t->sm_tilt = 0.0f;
    t->sm_vib = 0.0f;
    t->rate = 0.0f;
}

void thr_push(thr_t *t, const thr_sample_t *s)
{
    int raw;
    float tmp_t;
    float tmp_h;

    if (t == 0 || s == 0) {
        return;
    }
    t->buf[t->idx] = *s;
    t->idx = (t->idx + 1) % THR_BUF;
    if (t->count < THR_BUF) {
        t->count++;
    }

    last_win_mean(t, &t->sm_tilt, &t->sm_crack, &t->sm_vib, &tmp_t, &tmp_h);
    t->rate = thr_crack_rate(t, 1.0f);

    /* 热启动：只等短窗(10 点)填满即可判定，
     * 倾角/振动可立即响应；裂缝速率另有 60 点门槛（见 thr_judge_raw）
     */
    if (t->count < THR_WIN) {
        return;
    }

    raw = thr_judge_raw(t, 1.0f);
    t->raw_level = raw;          /* 记录未去抖的瞬时判定，便于诊断 */

    if (raw > (int)t->level) {
        t->up_cnt++;
        t->down_cnt = 0;
        if (t->up_cnt >= THR_DB_UP) {
            t->level = (thr_level_t)raw;
            t->up_cnt = 0;
        }
    } else if (raw < (int)t->level) {
        t->down_cnt++;
        t->up_cnt = 0;
        if (t->down_cnt >= THR_DB_DOWN) {
            t->level = (thr_level_t)raw;
            t->down_cnt = 0;
        }
    } else {
        t->up_cnt = 0;
        t->down_cnt = 0;
    }
}

float thr_crack_rate(const thr_t *t, float dt_sec)
{
    float c_first = 0.0f;
    float c_last = 0.0f;
    float d_tilt, d_vib, d_temp, d_humi;
    float dt_min;

    if (t == 0 || t->count < THR_BUF || dt_sec <= 0.0f) {
        return 0.0f;
    }
    /* 老窗口：缓冲区最老 THR_WIN 点 */
    block_mean(t, 0, THR_WIN, &d_tilt, &c_first, &d_vib, &d_temp, &d_humi);
    /* 新窗口：缓冲区最新 THR_WIN 点 */
    block_mean(t, THR_BUF - THR_WIN, THR_WIN, &d_tilt, &c_last, &d_vib, &d_temp, &d_humi);

    /* 两个窗口中心相距 THR_BUF - THR_WIN 个采样周期 */
    dt_min = ((float)(THR_BUF - THR_WIN) * dt_sec) / 60.0f;
    if (dt_min <= 0.0f) {
        return 0.0f;
    }
    return (c_last - c_first) / dt_min;
}

int thr_judge_raw(const thr_t *t, float dt_sec)
{
    float tilt, crack, vib, temp, humi;
    float rate;

    if (t == 0 || t->count <= 0) {
        return THR_LV_NORMAL;
    }
    last_win_mean(t, &tilt, &crack, &vib, &temp, &humi);
    /* 速率只在两种情况下参与判定：
     *   1) 趋势缓冲已填满（否则斜率无意义）
     *   2) 裂缝读数明显偏离零位（否则是悬空 ADC 的噪声，不能当"扩张"）
     */
    if (t->count >= THR_BUF && crack >= 0.30f) {
        rate = thr_crack_rate(t, dt_sec);
    } else {
        rate = 0.0f;
    }

    if (tilt >= THR_TILT_URGENT || crack >= THR_CRACK_URGENT ||
        rate >= THR_CRACK_RATE_URGENT || vib >= THR_VIB_URGENT) {
        return THR_LV_URGENT;
    }
    if (tilt >= THR_TILT_WARN || crack >= THR_CRACK_WARN ||
        rate >= THR_CRACK_RATE_WARN || vib >= THR_VIB_WARN) {
        return THR_LV_WARN;
    }
    if (tilt >= THR_TILT_WATCH) {
        return THR_LV_WATCH;
    }
    return THR_LV_NORMAL;
}

thr_level_t thr_level(const thr_t *t)
{
    if (t == 0) {
        return THR_LV_NORMAL;
    }
    return t->level;
}

const char *thr_reason(const thr_t *t, float dt_sec)
{
    float tilt, crack, vib, temp, humi;
    float rate;

    if (t == 0 || t->count <= 0) {
        return "no data";
    }
    last_win_mean(t, &tilt, &crack, &vib, &temp, &humi);
    /* 速率只在两种情况下参与判定：
     *   1) 趋势缓冲已填满（否则斜率无意义）
     *   2) 裂缝读数明显偏离零位（否则是悬空 ADC 的噪声，不能当"扩张"）
     */
    if (t->count >= THR_BUF && crack >= 0.30f) {
        rate = thr_crack_rate(t, dt_sec);
    } else {
        rate = 0.0f;
    }

    if (tilt >= THR_TILT_URGENT)       { return "tilt>=urgent"; }
    if (crack >= THR_CRACK_URGENT)     { return "crack>=urgent"; }
    if (rate >= THR_CRACK_RATE_URGENT) { return "crack_rate>=urgent"; }
    if (vib >= THR_VIB_URGENT)         { return "vibration>=urgent"; }
    if (tilt >= THR_TILT_WARN)         { return "tilt>=warn"; }
    if (crack >= THR_CRACK_WARN)       { return "crack>=warn"; }
    if (rate >= THR_CRACK_RATE_WARN)   { return "crack_rate>=warn"; }
    if (vib >= THR_VIB_WARN)           { return "vibration>=warn"; }
    if (tilt >= THR_TILT_WATCH)        { return "tilt>=watch"; }
    return "normal";
}

const char *thr_level_name(thr_level_t lv)
{
    switch (lv) {
    case THR_LV_NORMAL: return "normal";
    case THR_LV_WATCH:  return "watch";
    case THR_LV_WARN:   return "warn";
    case THR_LV_URGENT: return "urgent";
    default:            return "unknown";
    }
}

void thr_force_level(thr_t *t, thr_level_t lv)
{
    if (t == 0) {
        return;
    }
    t->level = lv;
    t->up_cnt = 0;
    t->down_cnt = 0;
}
