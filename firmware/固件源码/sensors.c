/**
 * sensors.c —— 板载 + 外接传感器驱动（硬件 I2C）
 *
 *   I2C0_M2 (SDA=PA0, SCL=PA1)：U10 MPU6050(0x68) 板载加速度计
 *                               U9  SHT30  (0x44) 温湿度
 *   I2C1_M0 (SDA=PB6, SCL=PB7)：外接 MPU6050 #1(0x68)、#2(0x69)
 */
#include "sensors.h"

#include "iot_i2c.h"
#include "iot_errno.h"
#include "los_task.h"

#include <math.h>
#include <stdio.h>

#define BUS_MAIN       EI2C0_M2        /* SDA=PA0, SCL=PA1 */
#define BUS_EXT        EI2C1_M0        /* SDA=PB6, SCL=PB7 */
#define I2C_BAUD       EI2C_FRE_100K

#define SHT30_ADDR     0x44

#define MPU_REG_PWR        0x6B
#define MPU_REG_SMPLRT     0x19
#define MPU_REG_CONFIG     0x1A
#define MPU_REG_ACCEL_CFG  0x1C
#define MPU_REG_WHOAMI     0x75
#define MPU_REG_ACCEL_XOUT 0x3B

typedef struct {
    unsigned int bus;
    unsigned char addr;
    int ok;
    float ax0;
    float ay0;
} accel_t;

static accel_t g_acc[SENSOR_MAX_ACCEL];
static int g_acc_cnt = 0;
static int g_sht_ok = 0;

static int rd_regs(unsigned int bus, unsigned char addr, unsigned char reg,
                   unsigned char *buf, unsigned int len)
{
    if (IoTI2cWrite(bus, addr, &reg, 1) != IOT_SUCCESS) {
        return -1;
    }
    if (IoTI2cRead(bus, addr, buf, len) != IOT_SUCCESS) {
        return -1;
    }
    return 0;
}

static int wr_reg(unsigned int bus, unsigned char addr, unsigned char reg, unsigned char val)
{
    unsigned char b[2];
    b[0] = reg;
    b[1] = val;
    return (IoTI2cWrite(bus, addr, b, 2) == IOT_SUCCESS) ? 0 : -1;
}

static int accel_raw(const accel_t *a, float *gx, float *gy, float *gz)
{
    unsigned char b[6];
    short ax, ay, az;

    if (!a->ok) {
        return -1;
    }
    if (rd_regs(a->bus, a->addr, MPU_REG_ACCEL_XOUT, b, 6) != 0) {
        return -1;
    }
    ax = (short)((b[0] << 8) | b[1]);
    ay = (short)((b[2] << 8) | b[3]);
    az = (short)((b[4] << 8) | b[5]);
    *gx = (float)ax / 16384.0f;
    *gy = (float)ay / 16384.0f;
    *gz = (float)az / 16384.0f;
    return 0;
}

static int accel_probe(unsigned int bus, unsigned char addr)
{
    unsigned char who = 0;

    if (rd_regs(bus, addr, MPU_REG_WHOAMI, &who, 1) != 0) {
        return -1;
    }
    wr_reg(bus, addr, MPU_REG_PWR, 0x00);
    LOS_Msleep(30);
    wr_reg(bus, addr, MPU_REG_SMPLRT, 0x09);
    wr_reg(bus, addr, MPU_REG_CONFIG, 0x03);
    wr_reg(bus, addr, MPU_REG_ACCEL_CFG, 0x00);
    return who;
}

int sensors_init(void)
{
    unsigned short found[8] = {0};
    unsigned int n, i;
    int who;

    g_acc_cnt = 0;
    g_sht_ok = 0;

    /* ---- 主板总线 ---- */
    if (IoTI2cInit(BUS_MAIN, I2C_BAUD) != IOT_SUCCESS) {
        printf("[i2c] main bus init failed\r\n");
        return -1;
    }
    n = IoTI2cScan(BUS_MAIN, found, sizeof(found) / sizeof(found[0]));
    printf("[i2c] main bus: %u dev:", n);
    for (i = 0; i < n && i < 8; i++) {
        printf(" 0x%02X", found[i]);
    }
    printf("\r\n");

    who = accel_probe(BUS_MAIN, 0x68);
    if (who > 0) {
        g_acc[g_acc_cnt].bus = BUS_MAIN;
        g_acc[g_acc_cnt].addr = 0x68;
        g_acc[g_acc_cnt].ok = 1;
        g_acc[g_acc_cnt].ax0 = 0.0f;
        g_acc[g_acc_cnt].ay0 = 0.0f;
        printf("[mpu1] onboard mpu6050 ok (who=0x%02X)\r\n", who);
        g_acc_cnt++;
    } else {
        printf("[mpu1] onboard mpu6050 NOT found\r\n");
    }

    /* SHT30 */
    {
        unsigned char cmd[2] = {0x24, 0x00};
        unsigned char d[6];
        if (IoTI2cWrite(BUS_MAIN, SHT30_ADDR, cmd, 2) == IOT_SUCCESS) {
            LOS_Msleep(20);
            if (IoTI2cRead(BUS_MAIN, SHT30_ADDR, d, 6) == IOT_SUCCESS) {
                g_sht_ok = 1;
            }
        }
        printf("[sht] sht30 @0x44 %s\r\n", g_sht_ok ? "ok" : "not found");
    }

    /* ---- 外接总线 ---- */
    if (IoTI2cInit(BUS_EXT, I2C_BAUD) != IOT_SUCCESS) {
        printf("[i2c] ext bus init FAILED (PB6/PB7)\r\n");
    } else {
        n = IoTI2cScan(BUS_EXT, found, sizeof(found) / sizeof(found[0]));
        printf("[i2c] ext bus: %u dev:", n);
        for (i = 0; i < n && i < 8; i++) {
            printf(" 0x%02X", found[i]);
        }
        printf("\r\n");

        who = accel_probe(BUS_EXT, 0x68);
        if (who > 0) {
            g_acc[g_acc_cnt].bus = BUS_EXT;
            g_acc[g_acc_cnt].addr = 0x68;
            g_acc[g_acc_cnt].ok = 1;
            g_acc[g_acc_cnt].ax0 = 0.0f;
            g_acc[g_acc_cnt].ay0 = 0.0f;
            printf("[mpu2] external mpu6050 #1 @0x68 ok\r\n");
            g_acc_cnt++;
        } else {
            printf("[mpu2] external mpu6050 #1 @0x68 NOT found\r\n");
        }

        who = accel_probe(BUS_EXT, 0x69);
        if (who > 0) {
            g_acc[g_acc_cnt].bus = BUS_EXT;
            g_acc[g_acc_cnt].addr = 0x69;
            g_acc[g_acc_cnt].ok = 1;
            g_acc[g_acc_cnt].ax0 = 0.0f;
            g_acc[g_acc_cnt].ay0 = 0.0f;
            printf("[mpu3] external mpu6050 #2 @0x69 ok\r\n");
            g_acc_cnt++;
        } else {
            printf("[mpu3] external mpu6050 #2 @0x69 NOT found (AD0 是否接 3.3V?)\r\n");
        }
    }

    printf("[sensors] total accelerometer(s): %d\r\n", g_acc_cnt);
    return 0;
}

int sensors_count(void) { return g_acc_cnt; }

int sensors_is_ok(int idx)
{
    return (idx >= 0 && idx < g_acc_cnt) ? g_acc[idx].ok : 0;
}

int sensors_calibrate(int idx, int samples)
{
    int i, n = 0;
    float sx = 0.0f, sy = 0.0f, gx, gy, gz;

    if (idx < 0 || idx >= g_acc_cnt || !g_acc[idx].ok) {
        return -1;
    }
    if (samples <= 0) {
        samples = 150;
    }
    for (i = 0; i < samples; i++) {
        if (accel_raw(&g_acc[idx], &gx, &gy, &gz) == 0) {
            sx += gx;
            sy += gy;
            n++;
        }
        LOS_Msleep(10);
    }
    if (n <= 0) {
        return -1;
    }
    g_acc[idx].ax0 = sx / (float)n;
    g_acc[idx].ay0 = sy / (float)n;
    printf("[cal] sensor%d offset=(%.3f, %.3f) g n=%d\r\n", idx,
           (double)g_acc[idx].ax0, (double)g_acc[idx].ay0, n);
    return 0;
}

void sensors_calibrate_all(int samples)
{
    int i;
    for (i = 0; i < g_acc_cnt; i++) {
        sensors_calibrate(i, samples);
    }
}

int sensors_read_accel(int idx, float *tilt_deg, float *vib_g)
{
    float gx, gy, gz, x, y, horiz, deg, mag;
    accel_t *a;

    if (idx < 0 || idx >= g_acc_cnt) {
        return -1;
    }
    a = &g_acc[idx];
    if (accel_raw(a, &gx, &gy, &gz) != 0) {
        return -1;
    }
    x = gx - a->ax0;
    y = gy - a->ay0;
    horiz = sqrtf(x * x + y * y);
    deg = atan2f(horiz, fabsf(gz)) * 57.2958f;
    if (deg < 0.30f) {
        deg = 0.0f;
    }
    *tilt_deg = deg;

    mag = sqrtf(gx * gx + gy * gy + gz * gz);
    *vib_g = fabsf(mag - 1.0f);
    return 0;
}

int sensors_env_ready(void) { return g_sht_ok; }

int sensors_read_env(float *temp_c, float *humi_rh)
{
    unsigned char cmd[2] = {0x24, 0x00};
    unsigned char d[6];
    unsigned short traw, hraw;

    if (!g_sht_ok) {
        return -1;
    }
    if (IoTI2cWrite(BUS_MAIN, SHT30_ADDR, cmd, 2) != IOT_SUCCESS) {
        return -1;
    }
    LOS_Msleep(20);
    if (IoTI2cRead(BUS_MAIN, SHT30_ADDR, d, 6) != IOT_SUCCESS) {
        return -1;
    }
    traw = (unsigned short)((d[0] << 8) | d[1]);
    hraw = (unsigned short)((d[3] << 8) | d[4]);
    *temp_c = -45.0f + 175.0f * ((float)traw / 65535.0f);
    *humi_rh = 100.0f * ((float)hraw / 65535.0f);
    return 0;
}

void sensors_diag(void)
{
    unsigned short found[8] = {0};
    unsigned int n, i;
    int who;

    printf("[diag] accel_count=%d\r\n", g_acc_cnt);

    n = IoTI2cScan(BUS_MAIN, found, sizeof(found) / sizeof(found[0]));
    printf("[diag] main bus dev=%u:", n);
    for (i = 0; i < n && i < 8; i++) {
        printf(" 0x%02X", found[i]);
    }
    printf("\r\n");

    /* 重新初始化外接总线，排除上一次初始化失败的可能 */
    IoTI2cInit(BUS_EXT, I2C_BAUD);
    n = IoTI2cScan(BUS_EXT, found, sizeof(found) / sizeof(found[0]));
    printf("[diag] ext bus dev=%u:", n);
    for (i = 0; i < n && i < 8; i++) {
        printf(" 0x%02X", found[i]);
    }
    printf("\r\n");

    who = rd_regs(BUS_EXT, 0x68, MPU_REG_WHOAMI, found, 1) == 0 ? found[0] : -1;
    printf("[diag] ext 0x68 who_am_i=%d %s\r\n", who, who > 0 ? "OK" : "NO-ACK");
    who = rd_regs(BUS_EXT, 0x69, MPU_REG_WHOAMI, found, 1) == 0 ? found[0] : -1;
    printf("[diag] ext 0x69 who_am_i=%d %s\r\n", who, who > 0 ? "OK" : "NO-ACK");
}
