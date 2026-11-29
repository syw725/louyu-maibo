/**
 * alarm.c —— 声光报警执行（原理图 PAGE07 OUTPUT SENSOR，高电平有效）
 *
 *   蜂鸣器   C5  ← Q5
 *   振动马达 C6  ← Q4
 *   RGB      B5(红) / B4(绿)  ← Q7 / Q6（蓝色 D0 编号待确认，暂不用）
 *
 * 设计要点：
 *   1) 紧急级的马达采用"间歇震动"（0.7s 震 + 0.3s 停）：
 *      停下的窗口里加速度计才能采到真实倾角，避免把震动算成倾角。
 *   2) alarm_tick() 由主循环每 100ms 调用，实现毫秒级节拍（鸣叫/震动节奏）。
 */
#include "alarm.h"
#include "port.h"
#include "iot_pwm.h"
#include <stdio.h>

static int g_level = 0;
static int g_tick100ms = 0;
static int g_muted = 0;

/* 把引脚复用强制切回 GPIO 功能后再输出。
 * 说明：PB4/PB5 默认可能被复用为 I2C0_M0 的 SDA/SCL，
 * 仅调用 LzGpioInit 不能保证切回 GPIO，必须显式写 pinctrl。
 */
static void pin_init_out(unsigned int id)
{
    PORT_GPIO_INIT(id);
    PinctrlSet(id, MUX_FUNC0, PULL_NONE, DRIVE_LEVEL0);   /* MUX_FUNC0 = GPIO */
    PORT_GPIO_SET_DIR(id, PORT_GPIO_DIR_OUT);
    PORT_GPIO_WRITE(id, 0);
}

/* 板载蜂鸣器为无源器件（MLT_7525），必须用 PWM 方波驱动才会发声。
 * 使用 PWM5_M0（GPIO0_PC5），约 2.7kHz / 50% 占空比。
 */
#define BUZZER_PWM_PORT   EPWMDEV_PWM5_M0
#define BUZZER_PWM_FREQ   2700
#define BUZZER_PWM_DUTY   50

static void buzzer(int on)
{
    static int inited = 0;
    static int cur = 0;

    if (!inited) {
        IoTPwmInit(BUZZER_PWM_PORT);
        inited = 1;
    }
    if (on && !cur) {
        IoTPwmStart(BUZZER_PWM_PORT, BUZZER_PWM_DUTY, BUZZER_PWM_FREQ);
        cur = 1;
    } else if (!on && cur) {
        IoTPwmStop(BUZZER_PWM_PORT);
        cur = 0;
    }
}
/* 马达改用 PWM 驱动以降低震动强度（GPIO 只有全开/全关，太猛）。
 * 25kHz 避免可闻噪声，占空比 35% 即可明显减弱。
 */
#define MOTOR_PWM_PORT   EPWMDEV_PWM6_M0
#define MOTOR_PWM_FREQ   25000
#define MOTOR_PWM_DUTY   45

static void vibrator(int on)
{
    static int inited = 0;
    static int cur = 0;

    if (!inited) {
        IoTPwmInit(MOTOR_PWM_PORT);
        inited = 1;
    }
    if (on && !cur) {
        IoTPwmStart(MOTOR_PWM_PORT, MOTOR_PWM_DUTY, MOTOR_PWM_FREQ);
        cur = 1;
    } else if (!on && cur) {
        IoTPwmStop(MOTOR_PWM_PORT);
        cur = 0;
    }
}

static void led(int r, int g, int b)
{
    PORT_GPIO_WRITE(PIN_LED_R, r ? 1 : 0);
    PORT_GPIO_WRITE(PIN_LED_G, g ? 1 : 0);
    PORT_GPIO_WRITE(PIN_LED_B, b ? 1 : 0);
}

/* 按当前等级与节拍输出到硬件 */
static void apply_outputs(void)
{
    if (g_muted && g_level < 3) {
        buzzer(0);
        vibrator(0);
        led(0, 0, 0);
        return;
    }

    switch (g_level) {
    case 0:                                   /* 正常：全灭 */
        buzzer(0);
        vibrator(0);
        led(0, 0, 0);
        break;
    case 1:                                   /* 关注：绿灯 */
        buzzer(0);
        vibrator(0);
        led(0, 1, 0);
        break;
    case 2:                                   /* 预警：黄灯（红+绿）+ 间歇鸣叫 */
        buzzer((g_tick100ms % 10) < 5 ? 1 : 0);
        vibrator(0);
        led(1, 1, 0);
        break;
    default:                                  /* 紧急：红灯 + 连鸣 + 间歇震动 */
        buzzer(1);
        vibrator((g_tick100ms % 10) < 7 ? 1 : 0);
        led(1, 0, 0);
        break;
    }
}

void alarm_init(void)
{
    /* 蜂鸣器引脚交给 PWM 复用，不做 GPIO 初始化 */
    /* 马达引脚交给 PWM 复用 */
    pin_init_out(PIN_LED_R);
    pin_init_out(PIN_LED_G);
    pin_init_out(PIN_LED_B);

    g_level = 0;
    g_tick100ms = 0;
    g_muted = 0;
    apply_outputs();
    printf("[alarm] outputs ready (buzzer=C5 motor=C6 ledR=B5 ledG=B4)\r\n");
}

void alarm_selftest(void)
{
    /* 三通道依次点亮，便于目视确认红/绿/蓝通道是否都正常 */
    printf("[alarm] RGB selftest: R...\r\n");
    led(1, 0, 0);
    PORT_MDELAY(250);
    led(0, 0, 0);

    printf("[alarm] RGB selftest: G...\r\n");
    led(0, 1, 0);
    PORT_MDELAY(250);
    led(0, 0, 0);

    printf("[alarm] RGB selftest: B...\r\n");
    led(0, 0, 1);
    PORT_MDELAY(250);
    led(0, 0, 0);

    buzzer(1);
    PORT_MDELAY(120);
    buzzer(0);
    printf("[alarm] selftest done\r\n");
}

void alarm_mute(void)
{
    g_muted = 1;
    buzzer(0);
    vibrator(0);
    led(0, 0, 0);
}

void alarm_apply(int level)
{
    if (level < 0) {
        level = 0;
    }
    if (level > 3) {
        level = 3;
    }
    if (level < g_level) {
        g_muted = 0;
    }
    g_level = level;
    apply_outputs();
}

void alarm_tick(void)
{
    g_tick100ms++;
    if (g_tick100ms >= 100) {
        g_tick100ms = 0;
    }
    apply_outputs();
}

int alarm_level(void)
{
    return g_level;
}
