# 楼宇脉搏 · 校园建筑健康状态监测与预警系统

> 第三届河南省高等学校信息技术应用创新大赛 · 开源鸿蒙赛道 · 赛题三
> 团队：吉祥三宝（郑州航空工业管理学院）

用 **20 元级的边缘节点**，把建筑的**倾斜、裂缝与温湿度**变成可连续监测、可分级预警、可闭环处置的数据。

---

## 一、项目概览

| 项 | 内容 |
|---|---|
| 主控 | 瑞芯微 RK2206（Cortex-M4F，OpenHarmony 3.0 LTS / LiteOS-M） |
| 传感器 | 板载 MPU6050 + 外接 MPU6050（双倾角）、SHT30 温湿度、位移电位器（裂缝） |
| 显示与报警 | 2.4" ST7789V 屏、RGB 灯、PWM 蜂鸣器、震动马达 |
| 联网 | 2.4GHz WiFi（UDP 单播 + 广播）+ 串口 JSON 双通道 |
| 应用端 | HarmonyOS ArkTS / ArkUI（Stage 模型） |
| 云端 | 华为云 IoTDA（MQTT QoS1、4 台设备、设备影子） |
| AI | 云端大模型辅助研判（优先华为云 ModelArts Studio，规则引擎兜底） |
| 核心指标 | 单节点外购 **<20 元**；板端响应 **<0.5 s**；实测误报 **0 次**；端到端云链路 **3~5 s** |

---

## 二、系统架构

```
                 ┌──────────── 板端 RK2206（边缘） ────────────┐
  倾斜 / 裂缝 / 温湿度 ──▶ 采集 10Hz ──▶ 5 点中值 ──▶ 四级判据 ──▶ 声光报警（本地）
                 │                                    │
                 └──────────── JSON（UDP 9000 + 串口 115200）──────┘
                                      │
                              本地网关（PC，8000）
                                      │  HTTP /api/points
                              IoTDA 桥接器（Python）
                          ┌───────────┴────────────┐
                 MQTT QoS1 │                        │ 读回设备影子
                    华为云 IoTDA                HTTP 8081
                  （3 测点 + 1 汇总）                │
                          │                        ▼
                          └──────────────▶ 鸿蒙 App（云端链路）
                                      断云 3~5 s 自动切本地链路（8000）
```

**设计取向**：采集与判定下沉到边缘（断网也能报警）；云端负责汇聚、展示和 AI 辅助研判。

---

## 三、功能

- **实时看板**：紧急告警置顶、全局指标、节点实时数据轮播
- **测点查询**：建筑 / 楼层 / 类型 / 状态多级筛选 + 关键字搜索
- **测点详情**：阈值、趋势、关联工单
- **事件闭环**：报警 → 确认 → 现场打卡 → 复查 → 处置 → 闭环，全程留痕
- **统计分析**：预警趋势、告警分布、处置时效、设备健康
- **双通道链路**：云端链路（8081）不可用时自动切本地链路（8000）
- **AI 辅助研判**：一句话结论 + 处置建议，失败自动回落规则引擎

---

## 四、判据

| 测点 | 关注 | 预警 | 紧急 |
|---|---|---|---|
| 倾角 | ≥1.5° | ≥3.0° | ≥6.0° |
| 裂缝宽度 | ≥2.0 mm | ≥3.0 mm | — |
| 环境温度 | ≥32 ℃ | ≥38 ℃ | ≥45 ℃ |

采样 10 Hz → 5 点中值滤波 → 每 0.2 s 判定；升级需连续 2 次确认（0.4 s），降级 1 次即恢复；振动仅作趋势展示，不参与分级。

---

## 五、仓库结构

```
firmware/           板端固件源码（C，OpenHarmony 轻量系统）
app-cloud/          鸿蒙 App 源码（云端链路 + 自动降级 + AI 研判，最终版）
app-submitted/      鸿蒙 App 源码（提交版 / 本地无线链路）
bridge/             IoTDA 桥接器 + AI 辅助研判模块（Python）
gateway/            本地串口/UDP 网关（Python）
scripts/            一键启动脚本（Windows）
simulation/         判定算法仿真与测试数据（Python）
docs/               设计方案、答辩 PPT
```

---

## 六、快速开始

### 1. 板端固件
参考 `firmware/README.md`，使用 RKDevTool + `rk2206_db_loader.bin` 烧录固件镜像。
运行后串口打印 `[net] udp sent #N (unicast=..., broadcast=...)` 表示双通道上报正常。

### 2. 本地网关 + 桥接器
```bat
:: 管理员运行（会临时关闭 Windows 防火墙以接收 UDP）
scripts\cloud_link_start.cmd
```
- 网关：`http://127.0.0.1:8000/api/points`
- 桥接器：`http://127.0.0.1:8081/api/points`、`/api/ai`

### 3. App
用 DevEco Studio 打开 `app-cloud/app`，或在模拟器安装 HAP。

### 4. AI 辅助研判（可选）
在 `bridge/` 下创建 `ai_key.txt` 写入大模型 API Key（或设置环境变量 `DEEPSEEK_API_KEY` / `HUAWEI_MAAS_KEY`），重启桥接器。
无 Key 时自动使用规则引擎，不影响任何功能。

---

## 七、关键实现

| 能力 | 位置 |
|---|---|
| 判据与分级状态机 | `firmware/threshold.c` |
| 双传感器与电位器采样 | `firmware/sensors.c`、`firmware/crack.c` |
| UDP 单播 + 广播 + 串口 | `firmware/net_udp.c` |
| 硬件抽象（换板只改一个文件） | `firmware/port.h` |
| 云端链路与自动降级 | `app-cloud/app/Stage/src/main/ets/data/CloudRepo.ets` |
| AI 研判显示与弹窗 | `app-cloud/app/Stage/src/main/ets/view/MonitorView.ets` |
| 工单判级与六步闭环 | `app-cloud/app/Stage/src/main/ets/service/OrderService.ets` |
| IoTDA 上报 + 影子读回 | `bridge/iotda_bridge.py` |
| AI 供应商链与降级 | `bridge/ai_advisor.py` |

---

## 八、说明

- 本仓库代码为参赛作品整理版；`docs/` 中的设计方案与答辩 PPT 对应提交材料。
- 云端链路与 AI 辅助研判为提交后扩展内容，不改变板端判定逻辑。
- AI 仅提供辅助建议，**不参与分级判定**；判定始终由板端判据表完成，模型不可用时自动降级为规则引擎。

---

## 九、作者与联系

- 作者：[@syw725](https://github.com/syw725)
- 团队：吉祥三宝 · 郑州航空工业管理学院
- 交流：欢迎在 **Issues** 提问或交流，也欢迎 Star ⭐

## 十、License

仅供学习交流与赛事存档使用，转载请注明出处。
