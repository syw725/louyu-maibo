/**
 * net_udp.h —— 板端 WiFi + UDP 上报通道
 *
 * 作用：把 report.c 组好的 JSON 报文，经板载 WiFi 以 UDP 发到 PC 网关，
 *       网关同时对外提供 /api/points，App 无需改动。
 * 备注：串口打印始终保留，方便无 WiFi 时调试与回退。
 */
#ifndef NET_UDP_H
#define NET_UDP_H

/** 初始化（等待 WiFi 获取 IP 后创建 socket）；返回 0 成功 */
int net_udp_init(void);

/** 发布函数，签名与 report_pub_fn 一致 */
int net_udp_publish(const char *topic, const char *payload, int qos);

/** 最近一次发送是否成功（调试用） */
int net_udp_last_ok(void);

#endif /* NET_UDP_H */
