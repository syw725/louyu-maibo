/**
 * crack.h / crack.c —— 裂缝位移采集（RK2206 SARADC，10bit，Vref=3.3V）
 *
 * 关键：必须在初始化时把 ADC 参考选为 AVDD（3.3V），否则默认参考不是 3.3V，
 *       量程会减半。这是官方例程里踩过的坑。
 */
#ifndef CRACK_H
#define CRACK_H

#include <stdint.h>

/** 初始化 ADC（含参考电压切换到 AVDD），返回 0 成功 */
int crack_adc_init(void);

/** 读一次原始码值（0..1023），返回 0 成功 */
int crack_read_raw(int ch, uint32_t *raw);

/** 读一次电压（V） */
float crack_read_volt(int ch);

/**
 * 读一次裂缝宽度（mm）
 * 电位器全行程 CRACK_FULL_RANGE_MM 对应 0~3.3V，线性换算。
 */
float crack_read_mm(int ch);

/** 打印所有 ADC 通道的原始值（接线自检用） */
void crack_adc_dump(void);

/** 是否至少有一个 ADC 通道可用 */
int crack_adc_ready(void);

#endif /* CRACK_H */
