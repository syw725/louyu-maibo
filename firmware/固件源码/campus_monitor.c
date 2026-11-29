/**
 * campus_monitor.c —— 板端主任务（赛题三 · 南向采集与预警）
 *
 * 测点：
 *   倾角A 板载 MPU6050      I2C0_M2 (PA0/PA1) 0x68
 *   倾角B 外接 MPU6050 #1   I2C1_M0 (PB6/PB7) 0x68
 *   倾角C 外接 MPU6050 #2   I2C1_M0 0x69（AD0 接 3.3V，可选）
 *   裂缝  电位器滑臂 → C4（ADC ch4，10mm 行程 → 0~10mm）
 *   环境  板载 SHT30 (0x44)
 *
 * 判定（全部走快通道，响应 < 0.5 秒）：
 *   倾角 1.5 / 3.0 / 6.0 度
 *   振动 0.6 / 1.5 g（无"关注"级）
 *   裂缝 2.0 / 3.0 mm（只看宽度，不判扩张速率）
 *   紧急级带 5°/0.6s 看门狗，避免震动自锁
 */
#include "crack.h"
#include "alarm.h"
#include "report.h"
#include "net_udp.h"
#include "port.h"
#include "sensors.h"
#include "lcd_ui.h"

#include "ohos_init.h"
#include <stdio.h>

#define TICK_MS            100
#define TICKS_PER_SEC      (1000 / TICK_MS)
#define REPORT_PERIOD_SEC  1

/* ---------------- 阈值 ---------------- */
#define TILT_WATCH         1.5f     /* 度 */
#define TILT_WARN          3.0f
#define TILT_URGENT        6.0f
#define VIB_WARN           0.6f     /* g（仅保留常量，不参与判定） */
#define VIB_URGENT         1.5f   /* 同上 */
#define CRACK_WARN         2.0f     /* mm */
#define CRACK_URGENT       3.0f

/* 环境温度阈值（℃，室内/半室外监测节点）
 * 依据：夏季室内设计温度 24~28℃（GB 50736）；混凝土内外温差 25℃、
 *       表面与环境温差 20℃ 是温度裂缝的控制线（大体积混凝土施工要求）；
 *       配电/电气设备长期工作温度上限约 60℃，环境 45℃ 以上视为异常高温。
 * 取 32/38/45 作为关注/预警/紧急三档，覆盖"环境偏热 → 热应力显著 → 疑似火险/设备故障"。
 */
#define TEMP_WATCH         32.0f
#define TEMP_WARN          38.0f
#define TEMP_URGENT        45.0f

#define UP_NEED            2        /* 连续 2 次（0.4s）确认升级 */
#define DOWN_NEED          1        /* 1 次（0.2s）即降级 */
#define QUIET_VIB          0.35f    /* 判定"静止"的振动门限 */
#define RING_N             5        /* 5 点中值 */

static float g_ring_tilt[SENSOR_MAX_ACCEL][RING_N];
static int   g_ring_idx[SENSOR_MAX_ACCEL];
static int   g_ring_n[SENSOR_MAX_ACCEL];
static float g_tilt[SENSOR_MAX_ACCEL];
static int   g_n_accel = 0;

static float g_crack_ring[RING_N];
static int   g_crack_idx = 0;
static int   g_crack_n = 0;
static float g_crack_now = 0.0f;

static float g_vib_now = 0.0f;
static float g_vib_peak = 0.0f;
static int   g_level = 0;
static int   g_up_cnt = 0;
static int   g_down_cnt = 0;
static int   g_urgent_low = 0;

static void ring_push(float *ring, int *idx, int *n, float v)
{
    ring[*idx] = v;
    *idx = (*idx + 1) % RING_N;
    if (*n < RING_N) {
        (*n)++;
    }
}

static float ring_median(const float *ring, int n)
{
    float tmp[RING_N];
    int a, b;

    if (n <= 0) {
        return 0.0f;
    }
    for (a = 0; a < n; a++) {
        tmp[a] = ring[a];
    }
    for (a = 1; a < n; a++) {
        float key = tmp[a];
        b = a - 1;
        while (b >= 0 && tmp[b] > key) {
            tmp[b + 1] = tmp[b];
            b--;
        }
        tmp[b + 1] = key;
    }
    return tmp[n / 2];
}

static float tilt_max_of(void)
{
    float m = 0.0f;
    int i;
    for (i = 0; i < g_n_accel; i++) {
        if (g_tilt[i] > m) {
            m = g_tilt[i];
        }
    }
    return m;
}

/* 只按倾角分级（用于第二测点的独立上报） */
static int judge_tilt_only(float tilt)
{
    if (tilt >= TILT_URGENT) {
        return 3;
    }
    if (tilt >= TILT_WARN) {
        return 2;
    }
    if (tilt >= TILT_WATCH) {
        return 1;
    }
    return 0;
}

/* 分级判定：只用倾角与裂缝。
 * 振动不参与分级——加速度计同时用于测倾角，振动会让倾角读数抖动，
 * 若再把振动作为判据，会出现"敲一下桌面就报警、倾角也跟着乱跳"的耦合问题。
 * 振动仍每秒采集并上报，供 App 作趋势展示。
 */
/* 环境温度分级：只用于环境异常提示，不改变结构判据 */
static int judge_temp(float t)
{
    if (t >= TEMP_URGENT) {
        return 3;
    }
    if (t >= TEMP_WARN) {
        return 2;
    }
    if (t >= TEMP_WATCH) {
        return 1;
    }
    return 0;
}

static int judge(float tilt, float crack)
{
    if (tilt >= TILT_URGENT || crack >= CRACK_URGENT) {
        return 3;
    }
    if (tilt >= TILT_WARN || crack >= CRACK_WARN) {
        return 2;
    }
    if (tilt >= TILT_WATCH) {
        return 1;
    }
    return 0;
}

int campus_monitor_init(void)
{
    int i;

    for (i = 0; i < SENSOR_MAX_ACCEL; i++) {
        g_ring_idx[i] = 0;
        g_ring_n[i] = 0;
        g_tilt[i] = 0.0f;
    }
    g_crack_idx = 0;
    g_crack_n = 0;
    g_crack_now = 0.0f;

    lcd_ui_init();

    sensors_init();

    /* WiFi + UDP 上报：始终挂上发布函数，未连上时自动退化为只发串口，
     * 连上后由 net_udp_publish 懒加载自动切换为无线，无需重启 */
    net_udp_init();
    report_set_pub(net_udp_publish);
    printf("[campus] udp uplink armed (wifi state=%d)\r\n", net_udp_last_ok());
    g_n_accel = sensors_count();
    if (g_n_accel > 0) {
        sensors_calibrate_all(120);
    }

    crack_adc_init();
    alarm_init();
    alarm_selftest();

    printf("\r\n[campus] init: accel=%d env=%d adc=%d\r\n",
           g_n_accel, sensors_env_ready(), crack_adc_ready());
    return 0;
}

void campus_monitor_run(void)
{
    int tick = 0;
    int sec = 0;
    float temp = 0.0f, humi = 0.0f;

    campus_monitor_init();

    for (;;) {
        int i;

        /* ---- 10Hz：加速度计（每 tick 3 次采样抓冲击峰值） ---- */
        {
            int rep;
            for (rep = 0; rep < 3; rep++) {
                for (i = 0; i < g_n_accel; i++) {
                    float t = 0.0f, v = 0.0f;
                    if (sensors_read_accel(i, &t, &v) == 0) {
                        if (v < QUIET_VIB) {
                            ring_push(g_ring_tilt[i], &g_ring_idx[i], &g_ring_n[i], t);
                            g_tilt[i] = ring_median(g_ring_tilt[i], g_ring_n[i]);
                        }
                        if (v > g_vib_peak) {
                            g_vib_peak = v;
                        }
                        if (v > g_vib_now) {
                            g_vib_now = v;
                        }
                    }
                }
                if (rep < 2) {
                    PORT_MDELAY(3);
                }
            }
        }
        g_vib_now *= 0.85f;

        /* ---- 10Hz：裂缝 ADC（快通道） ---- */
        {
            float c = crack_read_mm(ADC_CH_CRACK1);
            ring_push(g_crack_ring, &g_crack_idx, &g_crack_n, c);
            g_crack_now = ring_median(g_crack_ring, g_crack_n);
        }

        alarm_tick();
        tick++;

        /* ---- 每 0.2s：判定 + 刷新屏幕 ---- */
        if ((tick % 2) == 0) {
            float tmax = tilt_max_of();
            int want = judge(tmax, g_crack_now);

            if (want > g_level) {
                g_up_cnt++;
                g_down_cnt = 0;
                if (g_up_cnt >= UP_NEED) {
                    g_level = want;
                    g_up_cnt = 0;
                }
            } else if (want < g_level) {
                g_up_cnt = 0;
                if (want <= g_level - 2) {
                    g_level = want;
                    g_down_cnt = 0;
                } else {
                    g_down_cnt++;
                    if (g_down_cnt >= DOWN_NEED) {
                        g_level = want;
                        g_down_cnt = 0;
                    }
                }
            } else {
                g_up_cnt = 0;
                g_down_cnt = 0;
            }

            /* 紧急级看门狗：倾角 < 5° 持续 0.6s → 降为预警，停震取干净读数 */
            if (g_level >= 3) {
                if (tmax < 5.0f) {
                    g_urgent_low++;
                } else {
                    g_urgent_low = 0;
                }
                if (g_urgent_low >= 3) {
                    g_level = 2;
                    g_urgent_low = 0;
                    printf("[campus] watchdog: urgent -> warn (tilt=%.2f)\r\n", (double)tmax);
                }
            } else {
                g_urgent_low = 0;
            }

            alarm_apply(g_level);
            lcd_ui_update(g_tilt, g_n_accel, g_vib_now, g_crack_now,
                          temp, humi, g_level, sec,
                          (g_n_accel > 0), crack_adc_ready());
        }

        /* ---- 每秒：环境 + 上报 + 日志 ---- */
        if (tick >= TICKS_PER_SEC) {
            tick = 0;
            sec++;
            g_vib_peak = 0.0f;

            if (sensors_read_env(&temp, &humi) != 0) {
                temp = 0.0f;
                humi = 0.0f;
            }

            if ((sec % REPORT_PERIOD_SEC) == 0) {
                /* 测点 A：板载加速度计 */
                report_point("Bldg3", 3, "A3-3F-A01", "tilt",
                             g_tilt[0], 0.0f, g_vib_now,
                             temp, humi, g_level, "tilt/vib");
                /* 测点 B：外接加速度计（独立上报，便于 App 显示两个倾角） */
                if (g_n_accel > 1) {
                    float tilt_b = g_tilt[1];
                    report_point("Bldg3", 3, "A3-3F-A02", "tilt",
                                 tilt_b, 0.0f, g_vib_now,
                                 temp, humi, judge_tilt_only(tilt_b), "tilt");
                }
                /* 裂缝测点 */
                report_point("Bldg3", 3, "A3-3F-C01", "crack",
                             0.0f, g_crack_now, 0.0f,
                             temp, humi, g_level, "crack");
            }

            printf("[campus] t=%ds lv=%d env=%d t1=%.2f t2=%.2f vib=%.3f crack=%.2f T=%.1f H=%.1f\r\n",
                   sec, g_level, judge_temp(temp), (double)g_tilt[0],
                   (double)(g_n_accel > 1 ? g_tilt[1] : 0.0f),
                   (double)g_vib_now, (double)g_crack_now,
                   (double)temp, (double)humi);
        }

        PORT_MDELAY(TICK_MS);
    }
}

/* ================= 任务入口 ================= */
static void campus_monitor_thread(void)
{
    campus_monitor_run();
}

void campus_monitor_example(void)
{
    unsigned int thread_id;
    TSK_INIT_PARAM_S task = {0};
    unsigned int ret = LOS_OK;

    task.pfnTaskEntry = (TSK_ENTRY_FUNC)campus_monitor_thread;
    task.uwStackSize  = 8192;
    task.pcName       = "campus_mon";
    task.usTaskPrio   = 24;

    ret = LOS_TaskCreate(&thread_id, &task);
    if (ret != LOS_OK) {
        printf("[campus] task create failed: 0x%x\r\n", ret);
        return;
    }
    printf("[campus] task created\r\n");
}

APP_FEATURE_INIT(campus_monitor_example);
