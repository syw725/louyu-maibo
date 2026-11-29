/**
 * Mock 数据源 —— 为未接入测试板的测点提供可复现的演示数据。
 */

import {
  IMeasurementRepo, Measurement, MeasurementQuery, MeasurementListener,
  SensorType, unitOf, BUILDINGS, BuildingInfo
} from './IMeasurementRepo';

const SEED: number = 20261024;
const TICK_MS: number = 2000;
const SIM_MIN_PER_TICK: number = 20;

/** 线性同余伪随机，保证演示曲线可复现。 */
class Lcg {
  private state: number;

  constructor(seed: number) {
    this.state = seed >>> 0;
  }

  next(): number {
    this.state = (this.state * 1664525 + 1013904223) >>> 0;
    return this.state / 4294967296;
  }

  range(min: number, max: number): number {
    return min + this.next() * (max - min);
  }
}

class MockPoint {
  pointId: string = '';
  buildingId: string = '';
  floor: number = 1;
  type: SensorType = 'tilt';
  base: number = 0.15;
  amp: number = 0.15;
  phase: number = 0;
  crackBase: number = 0.05;
  crackPerDay: number = 0.12;
  spikeEvery: number = 0;
  tempBase: number = 24.0;
  tempAmp: number = 3.0;
  tempBias: number = 0;
  alarmValue: number = -1;
  forceAlarmFrom: number = -1;
  offline: boolean = false;
  hardwareManaged: boolean = false;
}

interface ListenerEntry {
  query: MeasurementQuery;
  callback: MeasurementListener;
}

export class MockRepo implements IMeasurementRepo {
  private points: MockPoint[] = [];
  private tickCount: number = 0;
  private rnd: Lcg = new Lcg(SEED);
  private handleSeq: number = 0;
  private listeners: Map<number, ListenerEntry> = new Map<number, ListenerEntry>();
  private excludedPointIds: Set<string> = new Set<string>();

  constructor(excludedPointIds: Set<string> = new Set<string>()) {
    this.excludedPointIds = excludedPointIds;
    this.buildPoints();
    setInterval(() => {
      this.tickCount++;
      this.pushAll();
    }, TICK_MS);
  }

  private buildPoints(): void {
    for (let b = 0; b < BUILDINGS.length; b++) {
      const building: BuildingInfo = BUILDINGS[b];
      const types: SensorType[] = this.typesOf(building.category);
      for (let floor = 1; floor <= building.floors; floor++) {
        for (let t = 0; t < types.length; t++) {
          const type: SensorType = types[t];
          const code: string = type === 'vibration' ? 'S' : (type === 'temp' ? 'T' : 'W');
          const sequence: string = type === 'crack' ? '02' : '01';
          const floorText: string = floor < 10 ? `0${floor}` : `${floor}`;
          const pointId: string = `${building.id}-F${floorText}-${code}${sequence}`;
          const point: MockPoint = this.make(pointId, building.id, floor, type);
          if (this.excludedPointIds.has(pointId)) {
            point.hardwareManaged = true;
          }
          this.points.push(point);
        }
      }
    }

    this.addHardwarePointIfMissing('JX-A-F01-W03', 'tilt');
    this.addHardwarePointIfMissing('JX-A-F01-T01', 'temp');

    for (let i = 0; i < this.points.length; i++) {
      const point: MockPoint = this.points[i];
      if (point.pointId === 'JX-A-F03-W01') {
        point.forceAlarmFrom = 2400;
      } else if (point.pointId === 'SS-2-F01-W01') {
        point.offline = true;
      } else if (point.pointId === 'JX-A-F03-S01') {
        point.spikeEvery = 90;
      } else if (point.pointId === 'CT-F01-S01') {
        point.spikeEvery = 80;
      } else if (point.pointId === 'SS-1-F03-W02') {
        point.crackBase = 2.1;
        point.crackPerDay = 0.05;
      } else if (point.pointId === 'CT-F01-T01') {
        point.tempBias = 13;
      } else if (point.pointId === 'SS-2-F04-T01') {
        point.tempBias = 12;
      } else if (point.pointId === 'JX-B-F02-S01') {
        point.alarmValue = 1.8;
      } else if (point.pointId === 'SS-2-F02-W02') {
        point.alarmValue = 3.4;
      } else if (point.pointId === 'TSG-F02-W01') {
        point.alarmValue = 1.8;
      }
    }
  }

  private addHardwarePointIfMissing(pointId: string, type: SensorType): void {
    if (!this.excludedPointIds.has(pointId)) {
      return;
    }
    for (let i = 0; i < this.points.length; i++) {
      if (this.points[i].pointId === pointId) {
        return;
      }
    }
    const point: MockPoint = this.make(pointId, 'JX-A', 1, type);
    point.hardwareManaged = true;
    this.points.push(point);
  }

  private typesOf(category: string): SensorType[] {
    if (category === '教学楼') {
      return ['tilt', 'crack', 'vibration'];
    }
    if (category === '寝室楼') {
      return ['tilt', 'crack', 'temp'];
    }
    if (category === '餐厅') {
      return ['vibration', 'crack', 'temp'];
    }
    return ['tilt', 'crack'];
  }

  private make(pointId: string, buildingId: string, floor: number, type: SensorType): MockPoint {
    const point: MockPoint = new MockPoint();
    point.pointId = pointId;
    point.buildingId = buildingId;
    point.floor = floor;
    point.type = type;
    point.phase = this.rnd.range(0, 6.28);
    if (type === 'tilt') {
      point.base = this.rnd.range(0.12, 0.22);
      point.amp = this.rnd.range(0.04, 0.09);
    } else if (type === 'crack') {
      point.crackBase = this.rnd.range(0.02, 0.05);
      point.crackPerDay = this.rnd.range(0.01, 0.03);
    } else if (type === 'temp') {
      point.tempBase = this.rnd.range(22.0, 28.0);
      point.tempAmp = this.rnd.range(2.0, 4.0);
    }
    return point;
  }

  private valueOf(point: MockPoint, minute: number): number {
    if (point.alarmValue >= 0) {
      return point.alarmValue;
    }
    if (point.type === 'tilt') {
      const dayCycle: number = Math.sin(2 * Math.PI * (minute % 1440) / 1440 + point.phase);
      let value: number = point.base + point.amp * dayCycle + this.rnd.range(-0.01, 0.01);
      if (point.forceAlarmFrom >= 0 && minute >= point.forceAlarmFrom) {
        value += (minute - point.forceAlarmFrom) * 0.08;
      }
      return Math.max(0, Math.min(value, 7.5));
    }
    if (point.type === 'crack') {
      return point.crackBase + point.crackPerDay * (minute / 1440) + this.rnd.range(0, 0.001);
    }
    if (point.type === 'temp') {
      const dayCycle: number = Math.sin(2 * Math.PI * (minute % 1440) / 1440 + point.phase);
      return Number((point.tempBase + point.tempAmp * dayCycle + point.tempBias +
        this.rnd.range(-0.2, 0.2)).toFixed(1));
    }
    let value: number = 0.015 + this.rnd.range(0, 0.02);
    if (point.spikeEvery > 0 && this.tickCount % point.spikeEvery < 6) {
      value += this.rnd.range(0.7, 1.8);
    }
    return value;
  }

  private snapshot(): Measurement[] {
    const minute: number = this.tickCount * SIM_MIN_PER_TICK;
    const list: Measurement[] = [];
    for (let i = 0; i < this.points.length; i++) {
      const point: MockPoint = this.points[i];
      if (point.hardwareManaged || point.offline) {
        list.push({
          pointId: point.pointId,
          buildingId: point.buildingId,
          floor: point.floor,
          type: point.type,
          value: null,
          unit: unitOf(point.type),
          battery: 0,
          online: false,
          ts: Date.now()
        });
        continue;
      }
      list.push({
        pointId: point.pointId,
        buildingId: point.buildingId,
        floor: point.floor,
        type: point.type,
        value: Number(this.valueOf(point, minute).toFixed(3)),
        unit: unitOf(point.type),
        battery: Math.max(5, 100 - minute / 720),
        online: true,
        ts: Date.now()
      });
    }
    return list;
  }

  private filter(list: Measurement[], query: MeasurementQuery): Measurement[] {
    const result: Measurement[] = [];
    for (let i = 0; i < list.length; i++) {
      const measurement: Measurement = list[i];
      if (query.buildingId !== undefined && measurement.buildingId !== query.buildingId) {
        continue;
      }
      if (query.floor !== undefined && measurement.floor !== query.floor) {
        continue;
      }
      if (query.type !== undefined && measurement.type !== query.type) {
        continue;
      }
      result.push(measurement);
    }
    return result;
  }

  private pushAll(): void {
    const all: Measurement[] = this.snapshot();
    this.listeners.forEach((entry: ListenerEntry) => {
      entry.callback(this.filter(all, entry.query));
    });
  }

  query(query: MeasurementQuery): Promise<Measurement[]> {
    return Promise.resolve(this.filter(this.snapshot(), query));
  }

  subscribe(query: MeasurementQuery, callback: MeasurementListener): number {
    this.handleSeq++;
    this.listeners.set(this.handleSeq, { query: query, callback: callback });
    callback(this.filter(this.snapshot(), query));
    return this.handleSeq;
  }

  unsubscribe(handle: number): void {
    this.listeners.delete(handle);
  }
}
