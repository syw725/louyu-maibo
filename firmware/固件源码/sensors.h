/**
 * sensors.h —— 板载 / 外接传感器接口
 *
 * 总线：
 *   I2C0_M2 (SDA=PA0, SCL=PA1)：板载 MPU6050(0x68) + SHT30(0x44)
 *   I2C1_M2 (SDA=PA2, SCL=PA3)：外接 MPU6050 #1(0x68) 与 #2(0x69)
 */
#ifndef SENSORS_H
#define SENSORS_H

#define SENSOR_MAX_ACCEL 3

int sensors_init(void);
int sensors_count(void);
int sensors_is_ok(int idx);

/** 零点标定（保持水平静止） */
int sensors_calibrate(int idx, int samples);
void sensors_calibrate_all(int samples);

/** 读取指定加速度计：倾角(度) 与 振动(g) */
int sensors_read_accel(int idx, float *tilt_deg, float *vib_g);

int sensors_env_ready(void);
int sensors_read_env(float *temp_c, float *humi_rh);

/** 在线诊断：扫描 I2C 总线并打印器件地址 */
void sensors_diag(void);

#endif
