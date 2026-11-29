/**
 * 历史数据服务 —— 为测点详情页的曲线保留最近 N 个采样点
 *
 * 说明：只记录实际收到的采样值，不生成合成历史数据。
 * 所有历史数据仅保存在内存中，重启即清空。
 *
 * 归属：B
 */

import { Measurement, SensorType, unitOf } from '../data/IMeasurementRepo';
import { RepoFactory } from '../data/RepoFactory';

const MAX_SAMPLES: number = 40;

class HistoryService {
  private samples: Map<string, number[]> = new Map<string, number[]>();
  private sampleSource: Map<string, string> = new Map<string, string>();
  private lastDeviceTs: Map<string, number> = new Map<string, number>();
  private lastDeviceValue: Map<string, number> = new Map<string, number>();
  private handle: number = -1;

  constructor() {
    this.handle = RepoFactory.get().subscribe({}, (list: Measurement[]) => {
      this.ingest(list);
    });
  }

  private ingest(list: Measurement[]): void {
    for (let i = 0; i < list.length; i++) {
      const m: Measurement = list[i];
      if (!m.online || m.value === null) {
        continue;
      }
      if (m.source === 'device') {
        const previousSource: string | undefined = this.sampleSource.get(m.pointId);
        const previousTs: number | undefined = this.lastDeviceTs.get(m.pointId);
        const previousValue: number | undefined = this.lastDeviceValue.get(m.pointId);
        if (previousSource !== 'device') {
          this.samples.set(m.pointId, [m.value]);
        } else if (previousTs !== undefined && m.ts <= previousTs && previousValue === m.value) {
          continue;
        } else {
          let deviceSamples: number[] | undefined = this.samples.get(m.pointId);
          if (deviceSamples === undefined) {
            deviceSamples = [];
            this.samples.set(m.pointId, deviceSamples);
          }
          deviceSamples.push(m.value);
          if (deviceSamples.length > MAX_SAMPLES) {
            deviceSamples.shift();
          }
        }
        this.sampleSource.set(m.pointId, 'device');
        this.lastDeviceTs.set(m.pointId, m.ts);
        this.lastDeviceValue.set(m.pointId, m.value);
        continue;
      }

      const previousSource: string | undefined = this.sampleSource.get(m.pointId);
      if (previousSource === 'device') {
        this.samples.set(m.pointId, [m.value]);
        this.sampleSource.set(m.pointId, 'received');
        this.lastDeviceTs.delete(m.pointId);
        this.lastDeviceValue.delete(m.pointId);
        continue;
      }
      let arr: number[] | undefined = this.samples.get(m.pointId);
      if (arr === undefined) {
        arr = [m.value];
        this.samples.set(m.pointId, arr);
        this.sampleSource.set(m.pointId, 'received');
      } else {
        arr.push(m.value);
        if (arr.length > MAX_SAMPLES) {
          arr.shift();
        }
      }
    }
  }

  get(pointId: string): number[] {
    const arr: number[] | undefined = this.samples.get(pointId);
    return arr === undefined ? [] : arr.slice();
  }
}

export const historyService: HistoryService = new HistoryService();

/** 图表配色（按传感器类型） */
export function typeColor(type: SensorType): string {
  if (type === 'tilt') {
    return '#3D7EFF';
  }
  if (type === 'crack') {
    return '#22C58B';
  }
  return '#8B5CF6';
}

/** 供页面展示的单位兜底 */
export function safeUnit(type: SensorType): string {
  return unitOf(type);
}
