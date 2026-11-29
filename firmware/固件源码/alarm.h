/**
 * alarm.h / alarm.c —— 本地声光预警（赛题必做 2）
 *
 * 动作映射：
 *   等级 0 正常  → 全灭
 *   等级 1 关注  → 绿灯常亮
 *   等级 2 预警  → 黄灯常亮 + 蜂鸣器间歇（1Hz）
 *   等级 3 紧急  → 红灯 + 蜂鸣器连鸣 + 继电器吸合（外接 12V 声光报警灯）
 */
#ifndef ALARM_H
#define ALARM_H

/** 初始化蜂鸣器 / RGB / 继电器 GPIO */
void alarm_init(void);

/** 上电自检：三色灯依次亮 + 短鸣一声（现场演示很加分） */
void alarm_selftest(void);

/** 按等级执行声光动作，需在 100ms 周期里持续调用（内部做间歇节拍） */
void alarm_apply(int level);

/** 每 100ms 调用一次，驱动鸣叫/震动节拍 */
void alarm_tick(void);

/** 当前报警等级 */
int alarm_level(void);

/** 立即静音（处置确认后调用） */
void alarm_mute(void);

#endif /* ALARM_H */
