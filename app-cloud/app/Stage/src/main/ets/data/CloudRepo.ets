/**
 * 云端数据源 —— 通过本地 IoTDA 桥接器读取真实测点。
 *
 * 数据链路：板端 → 网关 serial_gateway → iotda_bridge（MQTT 真实上报华为云，
 * 同时在本地开 HTTP 供数）→ 本仓库 HTTP 轮询读取。
 * 虚拟测点仍由内部 MockRepo 提供，测点映射、合并、订阅逻辑与 DeviceRepo 一致。
 */

import http from '@ohos.net.http';
import {
  IMeasurementRepo, Measurement, MeasurementQuery, MeasurementListener, SensorType
} from './IMeasurementRepo';
import { MockRepo } from './MockRepo';

const BRIDGE_HOST: string = '10.0.2.2'; // 模拟器访问宿主机的固定地址；真机改用电脑局域网 IP
const BRIDGE_PORT: number = 8081;      // 云端读回（主）
const LOCAL_PORT: number = 8000;       // 本地网关（降级备用）
const POLL_MS: number = 1000;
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
  data_source?: string;
}

interface DeviceListener {
  query: MeasurementQuery;
  callback: MeasurementListener;
}

export class CloudRepo implements IMeasurementRepo {
  private mock: MockRepo = new MockRepo(DEVICE_POINT_IDS);
  private real: Map<string, Measurement> = new Map<string, Measurement>();
  private request: http.HttpRequest = http.createHttp();
  private localMode: boolean = false;     // true = 已降级到本地网关
  private failCount: number = 0;
  private pollCount: number = 0;
  private busy: boolean = false;
  private listenerSeq: number = 0;
  private listeners: Map<number, DeviceListener> = new Map<number, DeviceListener>();
  private mockSnapshot: Measurement[] = [];
  private notificationPending: boolean = false;

  constructor() {
    this.mock.subscribe({}, (list: Measurement[]) => {
      this.mockSnapshot = list;
      this.notifyListeners();
    });
    this.poll();
    setInterval(() => this.poll(), POLL_MS);
  }

  /** 后台探测云端；成功才切回云端链路，不提前改标签 */
  private probeCloud(): void {
    const url: string = `http://${BRIDGE_HOST}:${BRIDGE_PORT}/api/points`;
    this.request.request(url, {
      method: http.RequestMethod.GET,
      connectTimeout: 1200,
      readTimeout: 1200
    }).then((response: http.HttpResponse) => {
      if (response.responseCode !== 200) {
        return;
      }
      const data: RawResponse = JSON.parse(response.result as string) as RawResponse;
      if (data.code !== 0 || !Array.isArray(data.points) || data.points.length === 0) {
        return;
      }
      // 云端真的可用 → 切回
      this.localMode = false;
      this.failCount = 0;
      AppStorage.setOrCreate('cloudFallbackLocal', false);
    }).catch(() => {
      // 探测失败：保持本地链路，不做任何切换
    });
  }

  private poll(): void {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.pollCount++;
    // 本地模式：每 15 次轮询在后台探测云端，只有真正连上才切回（避免标签来回闪）
    if (this.localMode && this.pollCount % 15 === 0) {
      this.probeCloud();
    }
    const port: number = this.localMode ? LOCAL_PORT : BRIDGE_PORT;
    const url: string = `http://${BRIDGE_HOST}:${port}/api/points`;
    this.request.request(url, {
      method: http.RequestMethod.GET,
      connectTimeout: 1500,
      readTimeout: 1500
    }).then((response: http.HttpResponse) => {
      if (response.responseCode !== 200) {
        return;
      }
      this.failCount = 0;
      const data: RawResponse = JSON.parse(response.result as string) as RawResponse;
      if (data.code !== 0 || !Array.isArray(data.points)) {
        return;
      }
      const updated: Map<string, Measurement> = new Map<string, Measurement>();
      const now: number = Date.now();
      for (let i = 0; i < data.points.length; i++) {
        this.applyPoint(data.points[i], now, updated);
      }
      const changed: boolean = !this.sameReadings(this.real, updated);
      this.real = updated;
      if (changed) {
        this.notifyListeners();
      }
    }).catch(() => {
      // 连续失败 2 次且还在云端模式 → 自动降级到本地网关
      this.failCount++;
      if (!this.localMode && this.failCount >= 2) {
        // 云端连续失败 → 先探测本地网关是否可用
        this.localMode = true;
        AppStorage.setOrCreate('cloudFallbackLocal', true);
      } else if (this.localMode && this.failCount >= 4) {
        // 本地也连续失败 → 取消降级，回到重试云端（避免"假本地"）
        this.localMode = false;
        this.failCount = 0;
        AppStorage.setOrCreate('cloudFallbackLocal', false);
      }
    }).finally(() => {
      this.busy = false;
    });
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

  /** true = 已降级到本地网关（供 UI 显示链路标签） */
  isLocalFallback(): boolean {
    return this.localMode;
  }

  private applyPoint(point: RawPoint, now: number, target: Map<string, Measurement>): void {
    if (point === null || point === undefined || typeof point.dev !== 'string') {
      return;
    }
    const ts: number = Number.isFinite(point.ts) && point.ts > 0
      ? Math.floor(point.ts * 1000)
      : now;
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
    value: number | undefined, unit: string, ts: number, humidity?: number): void {
    if (value === undefined || value === null || !Number.isFinite(value)) {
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
