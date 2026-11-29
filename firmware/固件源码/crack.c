/**
 * crack.c —— 裂缝位移采集（RK2206 SARADC，10bit，参考 3.3V）
 *
 * 重要：只初始化本工程用到的 ADC 通道（ch4/ch5），
 * 因为 PC0~PC3、PC6 是板载 2.4 寸屏（ST7789V）的 CS/CLK/MOSI/RES/DC，
 * 若把它们初始化为 ADC 功能，屏幕将无法点亮。
 *
 * 实测映射：ADC 通道 N 对应 GPIO0_PC(N)
 */
#include "crack.h"
#include "port.h"

#define ADC_CH_MAX   8

static int g_adc_ok[ADC_CH_MAX];

/* 本工程需要初始化的 ADC 通道 */
static const int g_adc_wanted[] = { ADC_CH_CRACK1 };   /* ch5 与蜂鸣器(C5)冲突 */

int crack_adc_init(void)
{
    unsigned int i;
    int ch;
    int ok_cnt = 0;

    for (i = 0; i < sizeof(g_adc_wanted) / sizeof(g_adc_wanted[0]); i++) {
        ch = g_adc_wanted[i];
        if (ch < 0 || ch >= ADC_CH_MAX) {
            continue;
        }
        g_adc_ok[ch] = (PORT_ADC_INIT((unsigned int)ch) == IOT_SUCCESS) ? 1 : 0;
        if (g_adc_ok[ch]) {
            ok_cnt++;
        }
        printf("[adc] ch%d init ok=%d (purpose=%s)\r\n", ch, g_adc_ok[ch],
               (ch == ADC_CH_CRACK1 || ch == ADC_CH_CRACK2) ? "crack" : "spare");
    }
    printf("[adc] init done, %d channel(s) ready (others reserved for LCD)\r\n", ok_cnt);
    return (ok_cnt > 0) ? 0 : -1;
}

int crack_read_raw(int ch, uint32_t *raw)
{
    unsigned int v = 0;
    unsigned int sum = 0;
    int i;

    if (raw == 0) {
        return -1;
    }
    if (ch < 0 || ch >= ADC_CH_MAX || !g_adc_ok[ch]) {
        *raw = 0;
        return -1;
    }
    for (i = 0; i < 4; i++) {
        if (PORT_ADC_READ((unsigned int)ch, &v) != IOT_SUCCESS) {
            return -1;
        }
        sum += v;
    }
    *raw = sum / 4;
    return 0;
}

float crack_read_volt(int ch)
{
    uint32_t raw = 0;

    if (crack_read_raw(ch, &raw) != 0) {
        return 0.0f;
    }
    return (float)raw * PORT_ADC_VREF / PORT_ADC_MAX;
}

float crack_read_mm(int ch)
{
    float volt = crack_read_volt(ch);

    if (volt <= 0.0f) {
        return 0.0f;
    }
    if (volt > PORT_ADC_VREF) {
        volt = PORT_ADC_VREF;
    }
    return volt / PORT_ADC_VREF * CRACK_FULL_RANGE_MM;
}

void crack_adc_dump(void)
{
    int ch;

    printf("[adc] ---- channel scan (raw 0..1023) ----\r\n");
    for (ch = 0; ch < ADC_CH_MAX; ch++) {
        uint32_t raw = 0;
        if (!g_adc_ok[ch]) {
            printf("[adc] ch%d : not available\r\n", ch);
            continue;
        }
        if (crack_read_raw(ch, &raw) == 0) {
            printf("[adc] ch%d : raw=%u  volt=%.3fV  mm=%.2f\r\n",
                   ch, (unsigned)raw,
                   (double)((float)raw * PORT_ADC_VREF / PORT_ADC_MAX),
                   (double)((float)raw / PORT_ADC_MAX * CRACK_FULL_RANGE_MM));
        } else {
            printf("[adc] ch%d : read fail\r\n", ch);
        }
    }
    printf("[adc] ------------------------------------\r\n");
}

int crack_adc_ready(void)
{
    int ch;
    for (ch = 0; ch < ADC_CH_MAX; ch++) {
        if (g_adc_ok[ch]) {
            return 1;
        }
    }
    return 0;
}
