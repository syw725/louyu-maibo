/**
 * report.c —— JSON 组包与发布
 */
#include "report.h"
#include <stdio.h>
#include <string.h>

static report_pub_fn g_pub = 0;

void report_set_pub(report_pub_fn fn)
{
    g_pub = fn;
}

int report_point(const char *building, int floor, const char *dev_id,
                 const char *type, float tilt, float crack, float vib,
                 float temp, float humi, int level, const char *reason)
{
    char topic[96];
    char payload[320];
    int len;

    if (dev_id == 0 || type == 0) {
        return -1;
    }
    snprintf(topic, sizeof(topic), "campus/%s/%dF/%s/%s",
             (building != 0) ? building : "bldg", floor, dev_id, type);
    len = snprintf(payload, sizeof(payload),
                   "{\"dev\":\"%s\",\"bldg\":\"%s\",\"floor\":%d,\"type\":\"%s\","
                   "\"tilt\":%.2f,\"crack\":%.3f,\"vib\":%.3f,"
                   "\"temp\":%.1f,\"humi\":%.0f,\"level\":%d,\"reason\":\"%s\"}",
                   dev_id, (building != 0) ? building : "bldg", floor, type,
                   (double)tilt, (double)crack, (double)vib,
                   (double)temp, (double)humi, level,
                   (reason != 0) ? reason : "normal");
    if (len <= 0 || len >= (int)sizeof(payload)) {
        return -1;
    }
    /* 串口始终打印，便于无网络时调试 */
    printf("[PUB] %s %s\n", topic, payload);
    if (g_pub != 0) {
        g_pub(topic, payload, 0);
    }
    return 0;
}

int report_alarm(const char *building, int floor, const char *dev_id,
                 const char *type, int level, float value,
                 const char *unit, const char *reason)
{
    char topic[96];
    char payload[320];
    int len;

    if (g_pub == 0 || dev_id == 0) {
        return -1;
    }
    snprintf(topic, sizeof(topic), "campus/alarm/%s", dev_id);
    len = snprintf(payload, sizeof(payload),
                   "{\"dev\":\"%s\",\"bldg\":\"%s\",\"floor\":%d,\"type\":\"%s\","
                   "\"level\":%d,\"value\":%.3f,\"unit\":\"%s\",\"reason\":\"%s\"}",
                   dev_id, (building != 0) ? building : "bldg", floor,
                   (type != 0) ? type : "unknown", level, (double)value,
                   (unit != 0) ? unit : "", (reason != 0) ? reason : "");
    if (len <= 0 || len >= (int)sizeof(payload)) {
        return -1;
    }
    printf("[PUB/QoS1] %s %s\n", topic, payload);
    if (g_pub != 0) {
        g_pub(topic, payload, 1);
    }
    return 0;
}
