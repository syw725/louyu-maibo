/**
 * 系统设置服务 —— 通知策略 / 阈值在线配置 / 临时屏蔽 / 审计日志 / 刷新周期
 *
 * 文档 Tab3 板块D、F、G 的持久化实现；阈值修改实时作用于告警判定。
 * 归属：B
 */

import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { SensorType, thresholdsOf } from '../data/IMeasurementRepo';
import { RefreshPeriod } from '../common/PointMeta';

const STORE_FILE: string = 'campus_health_store';
const STORE_KEY: string = 'settings_v1';

/** 每栋楼通知策略 */
export type BuildingNotify = 'all' | 'urgent_only' | 'off';

export interface AuditEntry {
  ts: number;
  actor: string;
  type: string;   // 阈值修改 / 告警屏蔽 / 权限变更 / 公告 / 系统
  text: string;
}

interface SettingsData {
  refreshPeriod: RefreshPeriod;
  emergencyPopup: boolean;      // 紧急告警弹窗+震动
  generalInApp: boolean;        // 一般告警应用内消息
  soundEmergency: string;       // 强提醒 / 标准
  soundGeneral: string;         // 标准 / 静音
  subOverLimit: boolean;        // 订阅超限告警
  subNear: boolean;             // 订阅临近阈值预警
  subOfflineRecover: boolean;   // 订阅设备离线恢复
  buildingNotify: string;       // buildingId -> BuildingNotify
  tiltTh: number[];
  crackTh: number[];
  vibrationTh: number[];
  tempTh: number[];
  shields: string;              // pointId -> 屏蔽截止时间戳
  audit: AuditEntry[];
}

class SettingsService {
  private store: preferences.Preferences | null = null;
  private d: SettingsData = SettingsService.freshData();

  private static freshData(): SettingsData {
    return {
      refreshPeriod: '30s',
      emergencyPopup: true,
      generalInApp: true,
      soundEmergency: '强提醒',
      soundGeneral: '标准',
      subOverLimit: true,
      subNear: true,
      subOfflineRecover: true,
      buildingNotify: '',
      tiltTh: thresholdsOf('tilt'),
      crackTh: thresholdsOf('crack'),
      vibrationTh: thresholdsOf('vibration'),
      tempTh: thresholdsOf('temp'),
      shields: '',
      audit: []
    };
  }

  init(ctx: common.Context): void {
    try {
      this.store = preferences.getPreferencesSync(ctx, { name: STORE_FILE });
      const raw: string = this.store.getSync(STORE_KEY, '') as string;
      if (raw.length > 0) {
        this.d = JSON.parse(raw) as SettingsData;
        this.d.tiltTh = thresholdsOf('tilt');
        this.d.crackTh = thresholdsOf('crack');
        this.d.vibrationTh = thresholdsOf('vibration');
        this.d.tempTh = thresholdsOf('temp');
        this.persist();
      }
    } catch (_) {
      this.store = null;
    }
  }

  private persist(): void {
    if (this.store === null) {
      return;
    }
    try {
      this.store.putSync(STORE_KEY, JSON.stringify(this.d));
      this.store.flush().catch(() => {});
    } catch (_) {
    }
  }

  // ---------------- 刷新周期 ----------------

  get refreshPeriod(): RefreshPeriod {
    return this.d.refreshPeriod;
  }

  setRefreshPeriod(p: RefreshPeriod): void {
    this.d.refreshPeriod = p;
    this.persist();
  }

  // ---------------- 通知设置 ----------------

  get emergencyPopup(): boolean {
    return this.d.emergencyPopup;
  }

  setEmergencyPopup(v: boolean): void {
    this.d.emergencyPopup = v;
    this.persist();
  }

  get generalInApp(): boolean {
    return this.d.generalInApp;
  }

  setGeneralInApp(v: boolean): void {
    this.d.generalInApp = v;
    this.persist();
  }

  get subOverLimit(): boolean {
    return this.d.subOverLimit;
  }

  setSubOverLimit(v: boolean): void {
    this.d.subOverLimit = v;
    this.persist();
  }

  get subNear(): boolean {
    return this.d.subNear;
  }

  setSubNear(v: boolean): void {
    this.d.subNear = v;
    this.persist();
  }

  get subOfflineRecover(): boolean {
    return this.d.subOfflineRecover;
  }

  setSubOfflineRecover(v: boolean): void {
    this.d.subOfflineRecover = v;
    this.persist();
  }

  get soundEmergency(): string {
    return this.d.soundEmergency;
  }

  setSoundEmergency(v: string): void {
    this.d.soundEmergency = v;
    this.persist();
  }

  get soundGeneral(): string {
    return this.d.soundGeneral;
  }

  setSoundGeneral(v: string): void {
    this.d.soundGeneral = v;
    this.persist();
  }

  notifyOf(buildingId: string): BuildingNotify {
    const map: Map<string, string> = this.parseMap(this.d.buildingNotify);
    const v: string | undefined = map.get(buildingId);
    return v === undefined ? 'all' : v as BuildingNotify;
  }

  setNotifyOf(buildingId: string, v: BuildingNotify): void {
    const map: Map<string, string> = this.parseMap(this.d.buildingNotify);
    map.set(buildingId, v);
    this.d.buildingNotify = this.dumpMap(map);
    this.persist();
  }

  private parseMap(raw: string): Map<string, string> {
    const out: Map<string, string> = new Map<string, string>();
    if (raw.length === 0) {
      return out;
    }
    const parts: string[] = raw.split('|');
    for (let i = 0; i < parts.length; i++) {
      const kv: string[] = parts[i].split('=');
      if (kv.length === 2) {
        out.set(kv[0], kv[1]);
      }
    }
    return out;
  }

  private dumpMap(m: Map<string, string>): string {
    const parts: string[] = [];
    m.forEach((v: string, k: string) => {
      parts.push(`${k}=${v}`);
    });
    return parts.join('|');
  }

  // ---------------- 阈值在线配置 ----------------

  /** 实时阈值：管理员在线修改后立即作用于告警判定与页面展示 */
  thresholdsFor(type: SensorType): number[] {
    if (type === 'tilt') {
      return this.d.tiltTh.slice();
    }
    if (type === 'crack') {
      return this.d.crackTh.slice();
    }
    if (type === 'temp') {
      return this.d.tempTh.slice();
    }
    return this.d.vibrationTh.slice();
  }

  setThresholds(type: SensorType, t: number[], actor: string): void {
    if (type === 'tilt') {
      this.d.tiltTh = t;
    } else if (type === 'crack') {
      this.d.crackTh = t;
    } else if (type === 'temp') {
      this.d.tempTh = t;
    } else {
      this.d.vibrationTh = t;
    }
    this.addAudit(actor, '阈值修改', `${type} 阈值调整为 ${t[0]} / ${t[1]} / ${t[2]}`);
    this.persist();
  }

  // ---------------- 临时屏蔽（主管权限） ----------------

  shieldUntil(pointId: string): number {
    const map: Map<string, string> = this.parseMap(this.d.shields);
    const v: string | undefined = map.get(pointId);
    return v === undefined ? 0 : Number(v);
  }

  isShielded(pointId: string): boolean {
    return this.shieldUntil(pointId) > Date.now();
  }

  shield(pointId: string, hours: number, actor: string): void {
    const until: number = Date.now() + hours * 3600000;
    const map: Map<string, string> = this.parseMap(this.d.shields);
    map.set(pointId, `${until}`);
    this.d.shields = this.dumpMap(map);
    this.addAudit(actor, '告警屏蔽', `${pointId} 临时屏蔽 ${hours} 小时（到期自动恢复）`);
    this.persist();
  }

  unshield(pointId: string, actor: string): void {
    const map: Map<string, string> = this.parseMap(this.d.shields);
    map.delete(pointId);
    this.d.shields = this.dumpMap(map);
    this.addAudit(actor, '告警屏蔽', `${pointId} 提前解除屏蔽`);
    this.persist();
  }

  // ---------------- 审计日志 ----------------

  addAudit(actor: string, type: string, text: string): void {
    this.d.audit.unshift({ ts: Date.now(), actor: actor, type: type, text: text });
    if (this.d.audit.length > 200) {
      this.d.audit.length = 200;
    }
    this.persist();
  }

  audits(): AuditEntry[] {
    return this.d.audit.slice();
  }
}

export const settingsService: SettingsService = new SettingsService();
