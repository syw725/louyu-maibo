/**
 * 测点元数据 —— 状态口径 / 原因标签 / 分组 / GPS / 电量
 *
 * 文档 Tab1 板块A、C 的判定依据集中在这里，页面只做展示。
 * 归属：B
 */

import { Measurement, SensorType } from '../data/IMeasurementRepo';

/** 文档状态标签：正常 / 一般告警 / 紧急告警 / 电量过低离线 / 通信离线 / 临近阈值预警 */
export type PointStatus = 'normal' | 'alarm' | 'urgent' | 'offline_power' | 'offline_comm' | 'near';

export function statusLabel(s: PointStatus, type?: SensorType): string {
  if (type === 'temp') {
    if (s === 'urgent') {
      return '紧急';
    }
    if (s === 'alarm') {
      return '预警';
    }
    if (s === 'near') {
      return '关注';
    }
  }
  if (s === 'urgent') {
    return '紧急告警';
  }
  if (s === 'alarm') {
    return '一般告警';
  }
  if (s === 'offline_power') {
    return '电量过低离线';
  }
  if (s === 'offline_comm') {
    return '通信离线';
  }
  if (s === 'near') {
    return '临近阈值预警';
  }
  return '正常';
}

/** 状态主色（与 Pal 状态色对应） */
export function statusColorKey(s: PointStatus, type?: SensorType): string {
  if (s === 'urgent') {
    return 'red';
  }
  if (s === 'alarm') {
    return type === 'temp' ? 'orange' : 'amber';
  }
  if (s === 'offline_power' || s === 'offline_comm') {
    return 'faint';
  }
  if (s === 'near') {
    return 'amber';
  }
  return 'mint';
}

/** 电量低于该值视作"电量过低离线" */
export const BATTERY_LOW: number = 10;
/** 临近阈值判定比例（达到注意阈值的 80%） */
export const NEAR_RATIO: number = 0.8;

/** 告警参考原因标签（只读，按传感器类型映射） */
export function causeTag(type: SensorType, offline: boolean): string {
  if (offline) {
    return '供电不稳';
  }
  if (type === 'tilt') {
    return '大风扰动';
  }
  if (type === 'vibration') {
    return '车辆震动';
  }
  if (type === 'temp') {
    return '空调散热';
  }
  return '结构形变';
}

/** 告警来源标记 */
export type AlarmSource = 'auto' | 'patrol';

export function sourceLabel(s: AlarmSource): string {
  return s === 'auto' ? '传感器自动上报' : '巡检手动上报';
}

/** 建筑 GPS 坐标（郑东校区示意坐标，可导航） */
export interface GpsInfo {
  lat: number;
  lng: number;
}

const BUILDING_GPS: Map<string, GpsInfo> = new Map<string, GpsInfo>([
  ['JX-A', { lat: 34.7812, lng: 113.8245 }],
  ['JX-B', { lat: 34.7816, lng: 113.8253 }],
  ['SS-1', { lat: 34.7795, lng: 113.8231 }],
  ['SS-2', { lat: 34.7791, lng: 113.8238 }],
  ['CT', { lat: 34.7803, lng: 113.8262 }],
  ['TSG', { lat: 34.7820, lng: 113.8236 }]
]);

export function gpsOf(buildingId: string): GpsInfo {
  const g: GpsInfo | undefined = BUILDING_GPS.get(buildingId);
  return g === undefined ? { lat: 34.7800, lng: 113.8240 } : g;
}

/** 测点分组：演示脚本涉及的承重/关键部位为"重点结构组"，其余为"普通测点组" */
const KEY_POINTS: Set<string> = new Set<string>([
  'JX-A-F03-W01', 'JX-A-F03-S01', 'JX-A-F05-W01', 'JX-A-F01-S01',
  'SS-1-F03-W02', 'SS-1-F02-W01', 'SS-2-F03-W02', 'SS-2-F04-W02',
  'CT-F01-S01', 'CT-F02-W02', 'TSG-F02-W01'
]);

export function isKeyPoint(pointId: string): boolean {
  return KEY_POINTS.has(pointId);
}

export function groupLabel(pointId: string): string {
  return KEY_POINTS.has(pointId) ? '重点结构组' : '普通测点组';
}

/** 由读数 + 在线 + 电量推导状态标签 */
export function statusOf(m: Measurement, thresholds: number[]): PointStatus {
  if (!m.online || m.value === null) {
    return m.battery > 0 && m.battery < BATTERY_LOW ? 'offline_power' : 'offline_comm';
  }
  if (m.source === 'device' && m.type === 'crack') {
    if (m.value >= thresholds[1]) {
      return 'urgent';
    }
    return m.value >= thresholds[0] ? 'alarm' : 'normal';
  }
  if (m.source === 'device' && m.type === 'vibration') {
    return 'normal';
  }
  if (m.type === 'temp') {
    if (m.value >= thresholds[2]) {
      return 'urgent';
    }
    if (m.value >= thresholds[1]) {
      return 'alarm';
    }
    return m.value >= thresholds[0] ? 'near' : 'normal';
  }
  if (m.value >= thresholds[2]) {
    return 'urgent';
  }
  if (m.value >= thresholds[1]) {
    return 'alarm';
  }
  if (m.value >= thresholds[0] * NEAR_RATIO) {
    return 'near';
  }
  return 'normal';
}

/** 自动刷新周期选项（文档 Tab1 板块E） */
export type RefreshPeriod = '30s' | '1min' | '5min' | 'off';

export function refreshMs(p: RefreshPeriod): number {
  if (p === '30s') {
    return 30000;
  }
  if (p === '1min') {
    return 60000;
  }
  if (p === '5min') {
    return 300000;
  }
  return 0;
}

/** "XX前"友好时间差 */
export function agoText(ts: number): string {
  const d: number = Date.now() - ts;
  if (d < 60000) {
    return '刚刚';
  }
  if (d < 3600000) {
    return `${Math.floor(d / 60000)} 分钟前`;
  }
  if (d < 86400000) {
    return `${Math.floor(d / 3600000)} 小时前`;
  }
  return `${Math.floor(d / 86400000)} 天前`;
}
