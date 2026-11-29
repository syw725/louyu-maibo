import http from '@ohos.net.http';
import {
  IMeasurementRepo, Measurement, MeasurementQuery, MeasurementListener, SensorType
} from './IMeasurementRepo';
import { MockRepo } from './MockRepo';

const GW_HOST: string = '10.0.2.2'; // 真机使用电脑的局域网 IP
const GW_PORT: number = 8000;
const POLL_MS: number = 800;
const DEVICE_POINT_IDS: Set<string> = new Set<string>([
  'JX-A-F01-W01',
  'JX-A-F01-W02',
  'JX-A-F01-W03',
  'JX-A-F01-S01',
  'JX-A-F01-T01'
]);

interface RawPoint {
  dev: string;
  type: string;
  tilt: number;
  crack: number;
  vib: number;
  temp: number;
  humi: number;
  level: number;
  ts: number;
}

interface RawResponse {
  code: number;
  points: RawPoint[];
  link?: string;
  link_age_s?: number;
}

interface DeviceListener {
  query: MeasurementQuery;
  callback: MeasurementListener;
}

export class DeviceRepo implements IMeasurementRepo {
  private mock: MockRepo = new MockRepo(DEVICE_POINT_IDS);
  private real: Map<string, Measurement> = new Map<string, Measurement>();
  private request: http.HttpRequest = http.createHttp();
  private busy: boolean = false;
  private listenerSeq: number = 0;
  private listeners: Map<number, DeviceListener> = new Map<number, DeviceListener>();
  private mockSnapshot: Measurement[] = [];
  private notificationPending: boolean = false;
  private currentLinkType: string = '';
  private reportedLinkAgeSec: number = 0;
  private linkStatusAt: number = 0;
  private linkStatusKnown: boolean = false;

  constructor() {
    this.mock.subscribe({}, (list: Measurement[]) => {
      this.mockSnapshot = list;
      this.notifyListeners();
    });
    this.poll();
    setInterval(() => this.poll(), POLL_MS);
  }

  private poll(): void {
    if (this.busy) {
      return;
    }
    this.busy = true;
    const url: string = `http://${GW_HOST}:${GW_PORT}/api/points`;
    this.request.request(url, {
      method: http.RequestMethod.GET,
      connectTimeout: 1500,
      readTimeout: 1500
    }).then((response: http.HttpResponse) => {
      if (response.responseCode !== 200) {
        return;
      }
      const data: RawResponse = JSON.parse(response.result as string) as RawResponse;
      if (data.code !== 0 || !Array.isArray(data.points)) {
        return;
      }
      this.updateLinkStatus(data);
      const updated: Map<string, Measurement> = new Map<string, Measurement>();
      const now: number = Date.now();
      for (let i = 0; i < data.points.length; i++) {
        this.applyPoint(data.points[i], now, updated);
      }
      if (updated.size === 0 && this.isLinkStale()) {
        return;
      }
      const changed: boolean = !this.sameReadings(this.real, updated);
      this.real = updated;
      if (changed) {
        this.notifyListeners();
      }
    }).catch(() => {
      // Keep the last valid device readings; link age reports the interruption.
    }).finally(() => {
      this.busy = false;
    });
  }

  private updateLinkStatus(data: RawResponse): void {
    if (typeof data.link !== 'string' || typeof data.link_age_s !== 'number' ||
      !Number.isFinite(data.link_age_s) || data.link_age_s < 0) {
      return;
    }
    this.currentLinkType = data.link;
    this.reportedLinkAgeSec = data.link_age_s;
    this.linkStatusAt = Date.now();
    this.linkStatusKnown = true;
  }

  linkType(): string {
    return this.currentLinkType;
  }

  isLinkStale(sec: number = 5): boolean {
    if (!this.linkStatusKnown) {
      return false;
    }
    const ageSec: number = this.reportedLinkAgeSec + (Date.now() - this.linkStatusAt) / 1000;
    return ageSec > sec;
  }

  private sameReadings(left: Map<string, Measurement>, right: Map<string, Measurement>): boolean {
    if (left.size !== right.size) {
      return false;
    }
    let same: boolean = true;
    left.forEach((previous: Measurement, pointId: string) => {
      const current: Measurement | undefined = right.get(pointId);
      if (current === undefined || previous.value !== current.value ||
        previous.online !== current.online || previous.humidity !== current.humidity) {
        same = false;
      }
    });
    return same;
  }

  private applyPoint(point: RawPoint, now: number, target: Map<string, Measurement>): void {
    if (point === null || point === undefined || typeof point.dev !== 'string') {
      return;
    }
    const ts: number = Number.isFinite(point.ts) && point.ts > 0 ? Math.floor(point.ts * 1000) : now;
    if (point.dev.indexOf('A02') >= 0) {
      this.put(target, 'JX-A-F01-W03', 'tilt', point.tilt, 'deg', ts);
      return;
    }
    if (point.type === 'tilt' || point.dev.indexOf('A01') >= 0) {
      this.put(target, 'JX-A-F01-W01', 'tilt', point.tilt, 'deg', ts);
      this.put(target, 'JX-A-F01-S01', 'vibration', point.vib, 'g', ts);
      this.put(target, 'JX-A-F01-T01', 'temp', point.temp, '℃', ts, point.humi);
    }
    if (point.type === 'crack' || point.dev.indexOf('C01') >= 0) {
      this.put(target, 'JX-A-F01-W02', 'crack', point.crack, 'mm', ts);
    }
  }

  private put(target: Map<string, Measurement>, pointId: string, type: SensorType,
    value: number, unit: string, ts: number, humidity?: number): void {
    if (!Number.isFinite(value)) {
      return;
    }
    const measurement: Measurement = {
      pointId: pointId,
      buildingId: 'JX-A',
      floor: 1,
      type: type,
      value: value,
      unit: unit,
      battery: 100,
      source: 'device',
      online: true,
      ts: ts
    };
    if (humidity !== undefined && Number.isFinite(humidity)) {
      measurement.humidity = humidity;
    }
    target.set(pointId, measurement);
  }

  private matches(measurement: Measurement, query: MeasurementQuery): boolean {
    if (query.buildingId !== undefined && measurement.buildingId !== query.buildingId) {
      return false;
    }
    if (query.floor !== undefined && measurement.floor !== query.floor) {
      return false;
    }
    return query.type === undefined || measurement.type === query.type;
  }

  private filter(list: Measurement[], query: MeasurementQuery): Measurement[] {
    const result: Measurement[] = [];
    for (let i = 0; i < list.length; i++) {
      if (this.matches(list[i], query)) {
        result.push(list[i]);
      }
    }
    return result;
  }

  private merge(mockList: Measurement[], query: MeasurementQuery): Measurement[] {
    const result: Measurement[] = mockList.slice();
    this.real.forEach((measurement: Measurement) => {
      if (!this.matches(measurement, query)) {
        return;
      }
      let replaced: boolean = false;
      for (let i = 0; i < result.length; i++) {
        if (result[i].pointId === measurement.pointId) {
          result[i] = measurement;
          replaced = true;
          break;
        }
      }
      if (!replaced) {
        result.push(measurement);
      }
    });
    return result;
  }

  private notifyListeners(): void {
    if (this.notificationPending) {
      return;
    }
    this.notificationPending = true;
    setTimeout(() => {
      this.notificationPending = false;
      const all: Measurement[] = this.merge(this.mockSnapshot, {});
      this.listeners.forEach((listener: DeviceListener) => {
        listener.callback(this.filter(all, listener.query));
      });
    }, 20);
  }

  query(query: MeasurementQuery): Promise<Measurement[]> {
    return Promise.resolve(this.filter(this.merge(this.mockSnapshot, {}), query));
  }

  subscribe(query: MeasurementQuery, callback: MeasurementListener): number {
    this.listenerSeq++;
    const handle: number = this.listenerSeq;
    const entry: DeviceListener = { query: query, callback: callback };
    this.listeners.set(handle, entry);
    callback(this.filter(this.merge(this.mockSnapshot, {}), query));
    return handle;
  }

  unsubscribe(handle: number): void {
    this.listeners.delete(handle);
  }
}
