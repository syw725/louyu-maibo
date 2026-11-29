/**
 * report.h / report.c —— MQTT 上报（组 JSON + 调用注入的发布函数）
 *
 * 不在这里写死 MQTT 客户端：把"发布"抽象成函数指针，
 * 你直接用配套 SDK 自带的 MQTT 例程（本地 broker / 阿里云）填进去即可。
 */
#ifndef REPORT_H
#define REPORT_H

#include <stdint.h>

/** 发布函数：返回 0 表示成功 */
typedef int (*report_pub_fn)(const char *topic, const char *payload, int qos);

void report_set_pub(report_pub_fn fn);

/** 周期性上报测点数据：campus/{building}/{floor}/{dev}/{type} */
int report_point(const char *building, int floor, const char *dev_id,
                 const char *type, float tilt, float crack, float vib,
                 float temp, float humi, int level, const char *reason);

/** 立即上报预警事件：campus/alarm/{dev} */
int report_alarm(const char *building, int floor, const char *dev_id,
                 const char *type, int level, float value,
                 const char *unit, const char *reason);

#endif /* REPORT_H */
