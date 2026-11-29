/**
 * 巡检任务服务 —— 待办页板块E
 *
 * 主管下发定点巡检/复查任务；巡检员现场打卡（记录+照片），记录绑定测点可溯源。
 * 复检发现隐患可直接新建关联告警工单。
 * 归属：B
 */

import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';

const STORE_FILE: string = 'campus_health_store';
const STORE_KEY: string = 'patrols_v1';

export interface PatrolTask {
  id: string;
  kind: string;        // 定点巡检 / 复查任务
  title: string;
  pointId: string;
  buildingId: string;
  creator: string;
  assignee: string;
  createdTs: number;
  dueTs: number;
  status: string;      // 待执行 / 已完成
  record: string;
  photos: number;      // 上传照片数（MVP 计数）
  doneTs: number;
  linkedOrderId: string;
  foundRisk: boolean;
}

export type PatrolListener = (list: PatrolTask[]) => void;

class PatrolService {
  private store: preferences.Preferences | null = null;
  private list: PatrolTask[] = [];
  private listeners: Map<number, PatrolListener> = new Map<number, PatrolListener>();
  private handleSeq: number = 0;
  private seq: number = 0;

  init(ctx: common.Context): void {
    try {
      this.store = preferences.getPreferencesSync(ctx, { name: STORE_FILE });
      const raw: string = this.store.getSync(STORE_KEY, '') as string;
      if (raw.length > 0) {
        this.list = JSON.parse(raw) as PatrolTask[];
        for (let i = 0; i < this.list.length; i++) {
          const n: number = Number(this.list[i].id.substring(1));
          if (!isNaN(n) && n > this.seq) {
            this.seq = n;
          }
        }
      } else {
        this.seed();
      }
    } catch (_) {
      this.store = null;
      this.seed();
    }
    this.emit();
  }

  private seed(): void {
    const now: number = Date.now();
    const H: number = 3600000;
    const push = (kind: string, title: string, pointId: string, buildingId: string,
      creator: string, assignee: string, ageH: number, dueH: number,
      status: string, record: string, photos: number, doneH: number,
      linkedOrderId: string, foundRisk: boolean): void => {
      this.seq++;
      this.list.push({
        id: `P${this.seq}`, kind: kind, title: title, pointId: pointId,
        buildingId: buildingId, creator: creator, assignee: assignee,
        createdTs: now - ageH * H, dueTs: now + dueH * H, status: status,
        record: record, photos: photos,
        doneTs: status === '已完成' ? now - doneH * H : 0,
        linkedOrderId: linkedOrderId, foundRisk: foundRisk
      });
    };
    push('复查任务', 'A 座教学楼 3F 倾角测点复查', 'JX-A-F03-W01', 'JX-A', '李工', '王峰',
      30, -2, '待执行', '', 0, 0, 'A5', false);
    push('定点巡检', '图书馆屋面裂缝例行巡检', 'TSG-F03-W02', 'TSG', '李工', '王峰',
      72, 20, '待执行', '', 0, 0, '', false);
    push('定点巡检', '1 号寝室楼 3F 裂缝巡查', 'SS-1-F03-W02', 'SS-1', '李工', '王峰',
      96, -30, '已完成', '现场复核裂缝宽度 0.33mm，已贴观测标靶，无新增裂缝', 2, 20, 'A4', false);
  }

  private persist(): void {
    if (this.store === null) {
      return;
    }
    try {
      this.store.putSync(STORE_KEY, JSON.stringify(this.list));
      this.store.flush().catch(() => {});
    } catch (_) {
    }
  }

  create(kind: string, title: string, pointId: string, buildingId: string,
    creator: string, assignee: string, dueHours: number, linkedOrderId: string): PatrolTask {
    this.seq++;
    const t: PatrolTask = {
      id: `P${this.seq}`, kind: kind, title: title, pointId: pointId,
      buildingId: buildingId, creator: creator, assignee: assignee,
      createdTs: Date.now(), dueTs: Date.now() + dueHours * 3600000,
      status: '待执行', record: '', photos: 0, doneTs: 0,
      linkedOrderId: linkedOrderId, foundRisk: false
    };
    this.list.unshift(t);
    this.persist();
    this.emit();
    return t;
  }

  /** 现场打卡；foundRisk=true 表示复检发现隐患（由调用方决定是否新建关联工单） */
  checkIn(id: string, record: string, photos: number, foundRisk: boolean): void {
    for (let i = 0; i < this.list.length; i++) {
      if (this.list[i].id === id) {
        this.list[i].status = '已完成';
        this.list[i].record = record;
        this.list[i].photos = photos;
        this.list[i].foundRisk = foundRisk;
        this.list[i].doneTs = Date.now();
        break;
      }
    }
    this.persist();
    this.emit();
  }

  all(): PatrolTask[] {
    return this.list.slice();
  }

  byPoint(pointId: string): PatrolTask[] {
    const out: PatrolTask[] = [];
    for (let i = 0; i < this.list.length; i++) {
      if (this.list[i].pointId === pointId) {
        out.push(this.list[i]);
      }
    }
    return out;
  }

  subscribe(cb: PatrolListener): number {
    this.handleSeq++;
    this.listeners.set(this.handleSeq, cb);
    cb(this.list.slice());
    return this.handleSeq;
  }

  unsubscribe(handle: number): void {
    this.listeners.delete(handle);
  }

  private emit(): void {
    const keys: number[] = Array.from(this.listeners.keys());
    for (let i = 0; i < keys.length; i++) {
      const cb: PatrolListener | undefined = this.listeners.get(keys[i]);
      if (cb !== undefined) {
        cb(this.list.slice());
      }
    }
  }
}

export const patrolService: PatrolService = new PatrolService();
