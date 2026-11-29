#include "net_udp.h"

#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <unistd.h>

#include "lz_hardware.h"
#include "config_network.h"

/* 目标：电脑网关 IP 与 UDP 端口（可在此修改） */
#define NET_UDP_DST_IP      "10.118.80.220"
#define NET_UDP_DST_PORT    9000
#define NET_UDP_LOCAL_PORT  9100
#define NET_UDP_BUF         512

static int g_fd = -1;
static int g_last_ok = 0;
static struct sockaddr_in g_dst;

static int wait_wifi_ip(void)
{
    WifiLinkedInfo info;
    int i;

    for (i = 0; i < 30; i++) {
        memset(&info, 0, sizeof(info));
        {
            int rc = GetLinkedInfo(&info);
            if ((i % 4) == 0) {
                struct in_addr a;
                a.s_addr = info.ipAddress;
                printf("[net] wait wifi: rc=%d state=%d ip=%s\r\n", rc,
                       (int)info.connState, inet_ntoa(a));
            }
            if (rc == WIFI_SUCCESS && info.connState == WIFI_CONNECTED && info.ipAddress != 0) {
                struct in_addr a;
                a.s_addr = info.ipAddress;
                printf("[net] wifi connected, ip=%s\r\n", inet_ntoa(a));
                return 0;
            }
        }
        LOS_Msleep(500);
    }
    printf("[net] wifi not ready\r\n");
    return -1;
}

int net_udp_init(void)
{
    struct sockaddr_in local;
    int flag = 1;

    if (g_fd >= 0) {
        return 0;
    }
    if (wait_wifi_ip() != 0) {
        return -1;
    }

    g_fd = socket(AF_INET, SOCK_DGRAM, 0);
    if (g_fd < 0) {
        printf("[net] socket failed\r\n");
        return -1;
    }
    setsockopt(g_fd, SOL_SOCKET, SO_REUSEADDR, &flag, sizeof(flag));

    memset(&local, 0, sizeof(local));
    local.sin_family = AF_INET;
    local.sin_addr.s_addr = htonl(INADDR_ANY);
    local.sin_port = htons(NET_UDP_LOCAL_PORT);
    if (bind(g_fd, (struct sockaddr *)&local, sizeof(local)) < 0) {
        printf("[net] bind failed\r\n");
        close(g_fd);
        g_fd = -1;
        return -1;
    }

    memset(&g_dst, 0, sizeof(g_dst));
    g_dst.sin_family = AF_INET;
    g_dst.sin_addr.s_addr = inet_addr(NET_UDP_DST_IP);
    g_dst.sin_port = htons(NET_UDP_DST_PORT);

    printf("[net] udp ready -> %s:%d\r\n", NET_UDP_DST_IP, NET_UDP_DST_PORT);

    /* 调试：单播 + 广播各发一包，打印返回值与 errno */
    {
        char testbuf[64];
        struct sockaddr_in t;
        int n;
        int r1;
        int r2;

        n = snprintf(testbuf, sizeof(testbuf), "[PUB] campus/test/udp TESTPACKET\n");
        t = g_dst;
        r1 = sendto(g_fd, testbuf, n, 0, (struct sockaddr *)&t, sizeof(t));
        printf("[net] test unicast ret=%d\r\n", r1);

        t.sin_addr.s_addr = inet_addr("255.255.255.255");
        r2 = sendto(g_fd, testbuf, n, 0, (struct sockaddr *)&t, sizeof(t));
        printf("[net] test broadcast ret=%d\r\n", r2);
    }
    return 0;
}

int net_udp_publish(const char *topic, const char *payload, int qos)
{
    char buf[NET_UDP_BUF];
    int len;
    int ret;
    static unsigned int s_calls = 0;
    static unsigned int s_ok = 0;

    (void)qos;
    s_calls++;

    if (g_fd < 0) {
        /* 每 20 次发布重试一次（约 5 秒） */
        if (s_calls % 20 != 1) {
            return -1;
        }
        if (net_udp_init() != 0) {
            g_last_ok = 0;
            return -1;
        }
    }

    len = snprintf(buf, sizeof(buf), "[PUB] %s %s\n",
                   (topic != 0) ? topic : "", (payload != 0) ? payload : "");
    if (len <= 0 || len >= (int)sizeof(buf)) {
        return -1;
    }

    ret = sendto(g_fd, buf, len, 0, (struct sockaddr *)&g_dst, sizeof(g_dst));
    if (ret < 0) {
        printf("[net] sendto failed ret=%d, will re-init\r\n", ret);
        close(g_fd);
        g_fd = -1;
        g_last_ok = 0;
        return -1;
    }
    g_last_ok = 1;
    s_ok++;
    if (s_ok % 60 == 1) {
        printf("[net] udp sent #%u ret=%d\r\n", s_ok, ret);
    }
    return 0;
}

int net_udp_last_ok(void)
{
    return g_last_ok;
}
