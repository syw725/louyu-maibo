/**
 * port.h —— 硬件移植层（RK2206 + OpenHarmony 3.0 LTS 轻量系统）
 *
 * 适配说明：
 *   - GPIO 用 IoT 接口：IoTGpioInit / IoTGpioSetDir / IoTGpioSetOutputVal / IoTGpioGetInputVal
 *   - ADC  用 IoT 接口：IoTAdcInit / IoTAdcGetVal（10bit，×3.3/1024）
 *   - 延时：LOS_Msleep(ms) + 自实现忙等 udelay(us)（LiteOS-M 无 LOS_Udelay）
 *   - 引脚名用 SDK 的 GPIO0_Pxx 宏
 */
#ifndef PORT_H
#define PORT_H

#include <stdint.h>

#include "iot_gpio.h"
#include "iot_adc.h"
#include "iot_errno.h"
#include "los_task.h"
#include "lz_hardware.h"

/* ================= GPIO ================= */
#define PORT_GPIO_INIT(id)          IoTGpioInit(id)
#define PORT_GPIO_DIR_IN            IOT_GPIO_DIR_IN
#define PORT_GPIO_DIR_OUT           IOT_GPIO_DIR_OUT
#define PORT_GPIO_SET_DIR(id, dir)  IoTGpioSetDir(id, dir)
#define PORT_GPIO_WRITE(id, val)    IoTGpioSetOutputVal(id, (IotGpioValue)(val))

static inline int port_gpio_read(unsigned int id)
{
    IotGpioValue v = IOT_GPIO_VALUE0;
    IoTGpioGetInputVal(id, &v);
    return (int)v;
}
#define PORT_GPIO_READ(id)          port_gpio_read(id)

/* ================= 延时 ================= */
#define PORT_MDELAY(ms)             LOS_Msleep(ms)

/* LiteOS-M 无微秒级延时，这里用忙等近似（约 1us 对应 20 次空循环 @200MHz） */
static inline void port_udelay(unsigned int us)
{
    volatile unsigned int i;
    while (us--) {
        for (i = 0; i < 20; i++) {
            __asm__ __volatile__("nop");
        }
    }
}
#define PORT_UDELAY(us)             port_udelay(us)

/* ================= ADC ================= */
#define PORT_ADC_INIT(ch)           IoTAdcInit(ch)
#define PORT_ADC_READ(ch, pval)     IoTAdcGetVal(ch, pval)
#define PORT_ADC_MAX                1024.0f
#define PORT_ADC_VREF               3.3f

/* ================= 引脚分配（最终版） =================
 * 注意：只有 GPIO0_PA0~PC7（编号 0~23）与 GPIO1_PD0 可作为 GPIO 使用。
 *
 *   LCD（硬件 SPI0_M1） : CS=PC0  CLK=PC1  MOSI=PC2  DC=PA4  RES=PC3
 *   板载 I2C（EI2C0_M2）: SDA=PA0  SCL=PA1  → 板载 MPU6050(0x68) / SHT30(0x44) / BH1750(0x23)
 *   外接 I2C（EI2C1_M0）: SDA=PB6  SCL=PB7  → 外接 MPU6050 #1(0x68) / #2(0x69)
 *   裂缝 ADC            : ch4 = PC4（电位器滑臂，两端接 3.3V / GND）
 *   蜂鸣器              : PC5（PWM5_M0，无源蜂鸣器需方波驱动）
 *   震动马达            : PC6（PWM6_M0，占空比 45%）
 *   RGB                 : R=PB5  G=GPIO1_PD0  B=PB4（PB4/PB5 需显式切回 GPIO 复用）
 */
#define PIN_I2C_SCL                 GPIO0_PA0
#define PIN_I2C_SDA                 GPIO0_PA1
#define PIN_BUZZER                  GPIO0_PC5   /* 蜂鸣器：高电平响（原理图 Q5/Q5 基极） */
#define PIN_VIBRATOR                GPIO0_PC6   /* 振动马达：高电平转（原理图 Q4） */
#define PIN_LED_R                   GPIO0_PB5   /* RGB 红（原理图 Q7） */
#define PIN_LED_G                   GPIO1_PD0   /* RGB 绿（原理图 Q6，E53_PWM7_M1_GPIO_D0） */
#define PIN_LED_B                   GPIO0_PB4   /* RGB 蓝（原理图 Q8） */

/* ADC 通道：ADC 通道 N 对应 GPIO0_PC(N)。
 * 只用 ch4（PC4）接裂缝电位器；ch5/ch6 分别被蜂鸣器、马达占用，不可用。
 */
#define ADC_CH_CRACK1               4
#define ADC_CH_CRACK2               4   /* 预留：与第一路同源，当前未使用 */

/* ================= 物理标定 ================= */
#define CRACK_FULL_RANGE_MM         10.0f   /* 实测电位器全行程 10mm */

#endif /* PORT_H */
