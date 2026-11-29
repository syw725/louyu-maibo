# 板端固件源码（RK2206 / OpenHarmony 轻量系统）

## 目录说明

| 文件 | 用途 |
|---|---|
| `campus_monitor.c` | 主任务：多测点调度、分级判定、环境温度研判、上报 |
| `sensors.c/h` | 硬件 I2C 驱动：板载 + 外接 MPU6050 双测点、SHT30 |
| `crack.c/h` | 裂缝 ADC 采集与换算（ch4，AVDD 参考） |
| `alarm.c/h` | 蜂鸣器（PWM）、RGB、震动马达 |
| `report.c/h` | JSON 组包与发布（串口始终打印；可注入发布函数） |
| `net_udp.c/h` | **WiFi + UDP 上报通道**（板端联网，把 JSON 发到 PC 网关） |
| `lcd.c/h`、`lcd_ui.c/h`、`cn_font18.h` | 2.4 寸屏驱动与中文界面（18×18 点阵字库） |
| `threshold.c/h` | 阈值常量（供参考，实际判定在 campus_monitor.c） |
| `port.h` | 硬件抽象层：所有引脚与 SDK 宏集中在此 |
| `BUILD.gn` | 编译描述（含头文件搜索路径与依赖） |
| `platform_patch/` | 需要改动的两个 SDK 文件（main.c / config_network.c），可直接对照 |

## 编译方法

1. 把本目录整体放入厂商 SDK：
   `applications/sample/wifi-iot/app/campus_monitor/`
2. 在应用入口创建任务调用 `campus_monitor_run()`（可参考 SDK 自带 demo 的 `APP_FEATURE_INIT`）
3. 执行：
   ```bash
   hb set -root .
   hb build -f
   ```
4. 产物：`out/rk2206/lockzhiner-rk2206/images/Firmware.img`
5. 用 RKDevTool 烧录（Loader: `rk2206_db_loader.bin`，MASKROM 模式）

## 双上报通道

固件默认**同时**支持两条通道：

- **串口**：每秒打印 `[PUB] campus/... {json}`，接 USB_UART 即可，无需任何配置
- **WiFi/UDP**：连接热点后，把同样的 JSON 用 UDP 发到 PC 网关 `10.118.80.220:9000`

WiFi 需要改 SDK 的两处（`platform_patch/` 里提供了改好的完整文件，可直接对照替换）：

### ① `device/rockchip/rk2206/sdk_liteos/board/main.c`

```c
// 取消注释，启用 WiFi 配置任务
ExternalTaskConfigNetwork();
```

### ② `device/rockchip/rk2206/sdk_liteos/board/src/config_network.c`

```c
#define ROUTE_SSID      "你的热点名"
#define ROUTE_PASSWORD  "你的热点密码"

static void TaskConfigWifiModeEntry()
{
    // 关键：板端实际从 Flash vendor 区读账号，必须在这里写进去
    set_wifi_config_route_ssid(printf,   ROUTE_SSID);
    set_wifi_config_route_passwd(printf, ROUTE_PASSWORD);
    ...
}
```

### ③ `net_udp.c` 里的目标地址

```c
#define NET_UDP_DST_IP      "10.118.80.220"   // 改成你电脑的局域网 IP
#define NET_UDP_DST_PORT    9000
```

### ④ 编译依赖

`BUILD.gn` 的 `include_dirs` 需包含：

```
"//device/rockchip/rk2206/sdk_liteos/board/include",
"//device/rockchip/rk2206/adapter/include/lz_hardware/",
"//third_party/musl/porting/liteos_m/kernel/include",
"//third_party/lwip/src/include",
"//third_party/lwip/src/include/lwip",
```

`deps` 需包含 `"//kernel/liteos_m/kal/posix"`。

## 上电后如何确认

串口（115200）应依次出现：

```
[net] wifi connected, ip=10.118.80.x
[net] udp ready -> 10.118.80.220:9000
[campus] udp uplink armed
[mpu1] onboard mpu6050 ok (who=0x68)
[mpu2] external mpu6050 #1 @0x68 ok
[i2c] ext bus: 1 dev: 0x68
```

之后每秒：

```
[campus] t=12s lv=0 env=0 t1=0.00 t2=0.81 vib=0.043 crack=0.02 T=22.5 H=55.0
[PUB] campus/Bldg3/3F/A3-3F-A01/tilt {"dev":"A3-3F-A01",...}
```

`env` 为环境温度等级（0 正常 / 1 关注 / 2 预警 / 3 紧急）。

> 若 WiFi 未连接，固件自动退化为"只发串口"，不影响本地判定与报警。
> 本地判定与报警完全在板端完成，断网不影响。
