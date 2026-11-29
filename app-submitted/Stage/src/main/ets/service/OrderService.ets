/**
 * 工单服务 —— 告警接收、协同处置、审核归档、超时管控（文档 Tab2 核心）
 *
 * 状态机：未认领 unclaimed → 处理中 processing → 待审核 review
 *         → 已闭环 closed / 误报归档 false_alarm
 * 规则：
 *  - 同一测点连续 3 次越界才生成工单（去抖）；5 分钟冷却
 *  - 测试板告警在真实读数恢复正常后自动闭环；同一测点只保留一条进行中的自动告警
 *  - 未认领工单短时间重复告警自动合并，3 次以上标注【疑似干扰告警】
 *  - 紧急工单 30 分钟未认领提醒主管，再 15 分钟升级推送；一般工单 4 小时无进展提醒
 *  - 台账持久化，重启不丢
 *
 * 归属：B
 */

import { Measurement, SensorType, unitOf } from '../data/IMeasurementRepo';
import { RepoFactory } from '../data/RepoFactory';
import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { settingsService } from './SettingsService';
import { messageService } from './MessageService';

const STORE_FILE: string = 'campus_health_store';
const STORE_KEY: string = 'work_orders_v2';
const DEMO_CLEANUP_KEY: string = 'virtual_point_data_cleaned_v1';
const SIMULATED_ORDER_CLEANUP_KEY: string = 'simulated_work_orders_cleaned_v1';
const MAX_LEDGER: number = 300;
const COOLDOWN_MS: number = 300000;
const MERGE_WINDOW_MS: number = 1800000;
const DEMO_SEED_ORDER_COUNT: number = 43;

export type OrderStatus = 'unclaimed' | 'processing' | 'review' | 'closed' | 'false_alarm';

export interface FlowEntry {
  ts: number;
  actor: string;
  text: string;
  kind: string; // 触发/合并/升级/认领/转派/移交/留言/处置/提交/撤回/驳回/审核/超时/优先级/手动发起
}

export interface OrderMsg {
  ts: number;
  actor: string;
  text: string;
}

export interface WorkOrder {
  id: string;
  pointId: string;
  buildingId: string;
  floor: number;
  type: SensorType;
  level: number;        // 告警等级 1/2/3（实时）
  priority: number;     // 工单优先级（主管可调）
  value: number;
  unit: string;
  source?: 'device';
  firstTs: number;
  lastTs: number;
  status: OrderStatus;
  readers: string[];
  claimedBy: string;
  claimedTs: number;
  assignees: string[];  // 协同人员
  conclusion: string;
  action: string;
  actionTs: number;
  photos: number;       // 佐证照片数（MVP 计数）
  submitter: string;
  submittedTs: number;
  result: string;
  archivist: string;
  archivedTs: number;
  rejectedReason: string;
  rejectTs: number;
  withdrawnCount: number;
  mergeCount: number;
  interference: boolean;
  timeoutStage: number; // 0 无 / 1 已提醒主管 / 2 已升级
  log: FlowEntry[];
  messages: OrderMsg[];
  patrolTaskId: string;
}

export type OrderListener = (list: WorkOrder[]) => void;

export function statusName(s: OrderStatus): string {
  if (s === 'unclaimed') {
    return '未认领';
  }
  if (s === 'processing') {
    return '处理中';
  }
  if (s === 'review') {
    return '待审核';
  }
  if (s === 'closed') {
    return '已闭环';
  }
  return '误报归档';
}

export function levelName(level: number): string {
  if (level >= 3) {
    return '紧急';
  }
  if (level === 2) {
    return '危险';
  }
  if (level === 1) {
    return '注意';
  }
  return '正常';
}

export function typeName(type: SensorType): string {
  if (type === 'tilt') {
    return '倾角';
  }
  if (type === 'crack') {
    return '裂缝';
  }
  if (type === 'temp') {
    return '温湿度';
  }
  return '加速度';
}

export function priorityName(p: number): string {
  if (p >= 3) {
    return '高';
  }
  if (p === 2) {
    return '中';
  }
  return '低';
}

class OrderService {
  private orders: WorkOrder[] = [];
  private active: Map<string, WorkOrder> = new Map<string, WorkOrder>();
  private listeners: Map<number, OrderListener> = new Map<number, OrderListener>();
  private streak: Map<string, number> = new Map<string, number>();
  private lastAlarmTs: Map<string, number> = new Map<string, number>();
  private handleSeq: number = 0;
  private seq: number = 0;
  private store: preferences.Preferences | null = null;
  private timerId: number = -1;

  constructor() {
    RepoFactory.get().subscribe({}, (list: Measurement[]) => {
      this.ingest(list);
    });
  }

  // ---------------- 初始化 / 持久化 ----------------

  init(ctx: common.Context): void {
    if (this.store !== null) {
      return;
    }
    try {
      this.store = preferences.getPreferencesSync(ctx, { name: STORE_FILE });
      const raw: string = this.store.getSync(STORE_KEY, '') as string;
      const live: WorkOrder[] = this.orders.slice();
      if (raw.length > 0) {
        let list: WorkOrder[] = JSON.parse(raw) as WorkOrder[];
        const demoCleanupDone: boolean = this.store.getSync(DEMO_CLEANUP_KEY, false) as boolean;
        if (!demoCleanupDone) {
          list = this.removeDemoSeedOrders(list);
          this.store.putSync(DEMO_CLEANUP_KEY, true);
        }
        const simulatedCleanupDone: boolean =
          this.store.getSync(SIMULATED_ORDER_CLEANUP_KEY, false) as boolean;
        if (!simulatedCleanupDone) {
          list = this.removeSimulatedOrders(list);
          this.store.putSync(SIMULATED_ORDER_CLEANUP_KEY, true);
        }
        this.restore(list, live);
      } else {
        this.store.putSync(DEMO_CLEANUP_KEY, true);
        this.store.putSync(SIMULATED_ORDER_CLEANUP_KEY, true);
        this.restore([], live);
      }
      this.emit();
    } catch (_) {
      this.store = null;
      return;
    }
    // 超时分级检查：每 30 秒一次
    this.timerId = setInterval(() => {
      this.checkTimeouts();
    }, 30000);
  }

  private restore(list: WorkOrder[], live: WorkOrder[]): void {
    const merged: WorkOrder[] = list.slice();
    for (let i = 0; i < live.length; i++) {
      merged.unshift(live[i]);
    }
    merged.sort((a: WorkOrder, b: WorkOrder) => b.firstTs - a.firstTs);
    this.orders = merged;
    if (this.reindex()) {
      this.persist();
    }
  }

  private removeDemoSeedOrders(list: WorkOrder[]): WorkOrder[] {
    const remaining: WorkOrder[] = [];
    for (let i = 0; i < list.length; i++) {
      const id: string = list[i].id;
      if (id.length < 2 || id.charAt(0) !== 'A') {
        remaining.push(list[i]);
        continue;
      }
      const sequence: number = Number(id.substring(1));
      if (!Number.isInteger(sequence) || sequence < 1 || sequence > DEMO_SEED_ORDER_COUNT) {
        remaining.push(list[i]);
      }
    }
    return remaining;
  }

  private removeSimulatedOrders(list: WorkOrder[]): WorkOrder[] {
    const remaining: WorkOrder[] = [];
    for (let i = 0; i < list.length; i++) {
      if (list[i].source === 'device') {
        remaining.push(list[i]);
      }
    }
    return remaining;
  }

  private reindex(): boolean {
    let maxSeq: number = 0;
    let changed: boolean = false;
    const activeAutomaticOrders: Map<string, WorkOrder> = new Map<string, WorkOrder>();
    this.active.clear();
    this.lastAlarmTs.clear();
    for (let i = 0; i < this.orders.length; i++) {
      const r: WorkOrder = this.orders[i];
      const n: number = Number(r.id.substring(1));
      if (!isNaN(n) && n > maxSeq) {
        maxSeq = n;
      }
      if (r.status === 'unclaimed' || r.status === 'processing' || r.status === 'review') {
        if (this.isAutomaticSensorOrder(r)) {
          const current: WorkOrder | undefined = activeAutomaticOrders.get(r.pointId);
          if (current !== undefined) {
            this.closeAutomaticOrder(r, Date.now(), '同一测点存在重复自动告警，系统已合并为最新一条');
            changed = true;
            continue;
          }
          activeAutomaticOrders.set(r.pointId, r);
        }
        if (!this.active.has(r.pointId)) {
          this.active.set(r.pointId, r);
        }
        const alarmTs: number = r.lastTs > 0 ? r.lastTs : r.firstTs;
        const previousTs: number | undefined = this.lastAlarmTs.get(r.pointId);
        if (previousTs === undefined || alarmTs > previousTs) {
          this.lastAlarmTs.set(r.pointId, alarmTs);
        }
      }
    }
    this.seq = maxSeq;
    return changed;
  }

  private closeAutomaticOrder(order: WorkOrder, ts: number, reason: string): void {
    order.status = 'closed';
    order.result = reason;
    order.conclusion = reason;
    order.archivist = '系统自动恢复';
    order.archivedTs = ts;
    this.log(order, '系统', reason, '自动恢复');
  }

  private isAutomaticSensorOrder(order: WorkOrder): boolean {
    return order.log.length === 0 || order.log[0].kind !== '手动发起';
  }

  private persist(): void {
    if (this.store === null) {
      return;
    }
    const src: WorkOrder[] = this.orders.length > MAX_LEDGER
      ? this.orders.slice(0, MAX_LEDGER) : this.orders;
    try {
      this.store.putSync(STORE_KEY, JSON.stringify(src));
      this.store.flush().catch(() => {});
    } catch (_) {
    }
  }

  private trimLedger(): void {
    while (this.orders.length > MAX_LEDGER) {
      let removed: boolean = false;
      for (let i = this.orders.length - 1; i >= 0; i--) {
        const s: OrderStatus = this.orders[i].status;
        if (s === 'closed' || s === 'false_alarm') {
          this.orders.splice(i, 1);
          removed = true;
          break;
        }
      }
      if (!removed) {
        break;
      }
    }
  }

  // ---------------- 告警生成（去抖 / 冷却 / 合并降噪） ----------------

  private evalLevel(m: Measurement): number {
    if (!m.online || m.value === null) {
      return 0;
    }
    const t: number[] = settingsService.thresholdsFor(m.type);
    const v: number = m.value;
    if (m.source === 'device' && m.type === 'vibration') {
      return 0;
    }
    if (m.source === 'device' && m.type === 'crack') {
      return v >= t[1] ? 3 : (v >= t[0] ? 2 : 0);
    }
    if (v >= t[2]) {
      return 3;
    }
    if (v >= t[1]) {
      return 2;
    }
    if (v >= t[0]) {
      return 1;
    }
    return 0;
  }

  /** 通知闸门：订阅项 + 楼栋策略 + 全局开关过滤 */
  private allowNotify(level: number, buildingId: string): boolean {
    if (!settingsService.subOverLimit) {
      return false; // 未订阅超限告警
    }
    const bn: string = settingsService.notifyOf(buildingId);
    if (bn === 'off') {
      return false;
    }
    if (bn === 'urgent_only' && level < 3) {
      return false;
    }
    if (level >= 3) {
      return settingsService.emergencyPopup;
    }
    return settingsService.generalInApp;
  }

  private ingest(list: Measurement[]): void {
    let changed: boolean = false;
    for (let i = 0; i < list.length; i++) {
      const m: Measurement = list[i];
      if (m.value === null) {
        continue;
      }
      const lv: number = this.evalLevel(m);
      if (settingsService.isShielded(m.pointId)) {
        continue; // 临时屏蔽期间不生成/升级工单
      }
      const rec: WorkOrder | undefined = this.active.get(m.pointId);
      const s0: number | undefined = this.streak.get(m.pointId);
      const s: number = (s0 === undefined ? 0 : s0) + 1;
      this.streak.set(m.pointId, s);

      if (lv > 0) {
        if (rec === undefined) {
          const last0: number | undefined = this.lastAlarmTs.get(m.pointId);
          const last: number = last0 === undefined ? 0 : last0;
          if (s >= 3 && (m.ts - last) > COOLDOWN_MS) {
            this.seq++;
            const item: WorkOrder = this.makeOrder(`A${this.seq}`, m, lv, m.ts);
            this.orders.unshift(item);
            this.trimLedger();
            this.active.set(m.pointId, item);
            this.lastAlarmTs.set(m.pointId, m.ts);
            if (this.allowNotify(lv, m.buildingId)) {
              messageService.push('新告警', `${levelName(lv)}告警 · ${m.pointId}`,
                `${m.buildingId} ${m.floor}F 实时读数 ${m.value}${unitOf(m.type)}`, item.id, lv >= 3);
            }
            changed = true;
          }
        } else if (rec.status === 'unclaimed' &&
          (m.ts - rec.firstTs) < MERGE_WINDOW_MS) {
          // 降噪：未认领工单短时间重复告警自动合并
          rec.value = m.value;
          rec.lastTs = m.ts;
          rec.mergeCount++;
          if (lv > rec.level) {
            const from: string = levelName(rec.level);
            rec.level = lv;
            this.log(rec, '系统', `告警等级由${from}升为${levelName(lv)}`, '升级');
            if (this.allowNotify(3, m.buildingId)) {
              messageService.push('升级', `告警升级 · ${rec.id}`,
                `${rec.pointId} 等级升为${levelName(lv)}`, rec.id, rec.level >= 3);
            }
          }
          if (rec.mergeCount >= 3 && !rec.interference) {
            rec.interference = true;
            this.log(rec, '系统', '短时重复告警已自动合并（疑似干扰告警）', '合并');
            changed = true;
          }
        } else if (lv > rec.level) {
          const from: string = levelName(rec.level);
          rec.level = lv;
          rec.value = m.value;
          rec.lastTs = m.ts;
          this.log(rec, '系统', `告警等级由${from}升为${levelName(lv)}`, '升级');
          if (this.allowNotify(3, m.buildingId)) {
            messageService.push('升级', `告警升级 · ${rec.id}`,
              `${rec.pointId} 等级升为${levelName(lv)}`, rec.id, rec.level >= 3);
          }
          changed = true;
        }
      } else {
        this.streak.set(m.pointId, 0);
        if (rec !== undefined && rec.source === 'device' &&
          this.isAutomaticSensorOrder(rec) && m.online) {
          this.closeAutomaticOrder(rec, Date.now(),
            m.source === 'device' ? '测试板数据恢复正常，系统自动闭环' : '测点数据恢复正常，系统自动闭环');
          this.active.delete(m.pointId);
          this.lastAlarmTs.set(m.pointId, m.ts);
          changed = true;
        }
      }
    }
    if (changed) {
      this.emit();
    }
  }

  private makeOrder(id: string, m: Measurement, lv: number, ts: number): WorkOrder {
    const o: WorkOrder = {
      id: id, pointId: m.pointId, buildingId: m.buildingId, floor: m.floor,
      type: m.type, level: lv, priority: lv, value: m.value === null ? 0 : m.value,
      unit: unitOf(m.type), source: m.source, firstTs: ts, lastTs: ts, status: 'unclaimed',
      readers: [], claimedBy: '', claimedTs: 0, assignees: [],
      conclusion: '', action: '', actionTs: 0, photos: 0,
      submitter: '', submittedTs: 0, result: '', archivist: '', archivedTs: 0,
      rejectedReason: '', rejectTs: 0, withdrawnCount: 0,
      mergeCount: 0, interference: false, timeoutStage: 0,
      log: [], messages: [], patrolTaskId: ''
    };
    o.log.push({ ts: ts, actor: '系统', text: `传感器越限自动生成${levelName(lv)}工单`, kind: '触发' });
    return o;
  }

  private log(o: WorkOrder, actor: string, text: string, kind: string): void {
    o.log.push({ ts: Date.now(), actor: actor, text: text, kind: kind });
  }

  // ---------------- 流转操作 ----------------

  all(): WorkOrder[] {
    return this.orders.slice();
  }

  getById(id: string): WorkOrder | undefined {
    for (let i = 0; i < this.orders.length; i++) {
      if (this.orders[i].id === id) {
        return this.orders[i];
      }
    }
    return undefined;
  }

  countByStatus(): number[] {
    const c: number[] = [0, 0, 0, 0, 0]; // 全部在 all 里另算；此处 未认领/处理中/待审核/已闭环/误报
    for (let i = 0; i < this.orders.length; i++) {
      const s: OrderStatus = this.orders[i].status;
      if (s === 'unclaimed') {
        c[0]++;
      } else if (s === 'processing') {
        c[1]++;
      } else if (s === 'review') {
        c[2]++;
      } else if (s === 'closed') {
        c[3]++;
      } else {
        c[4]++;
      }
    }
    return c;
  }

  /** 未闭环紧急工单，按测点去重（同一测点只保留最新一条），避免角标虚高与置顶栏重复卡 */
  private urgentOpenDedup(): WorkOrder[] {
    const byPoint: Map<string, WorkOrder> = new Map<string, WorkOrder>();
    for (let i = 0; i < this.orders.length; i++) {
      const o: WorkOrder = this.orders[i];
      if (o.level >= 3 && (o.status === 'unclaimed' || o.status === 'processing' || o.status === 'review')) {
        const prev: WorkOrder | undefined = byPoint.get(o.pointId);
        if (prev === undefined || o.firstTs > prev.firstTs) {
          byPoint.set(o.pointId, o);
        }
      }
    }
    const out: WorkOrder[] = [];
    byPoint.forEach((v: WorkOrder) => {
      out.push(v);
    });
    out.sort((a: WorkOrder, b: WorkOrder) => b.firstTs - a.firstTs);
    return out;
  }

  /** 紧急未闭环数量（Tab 角标 / 监测置顶栏），按测点去重 */
  urgentOpenCount(): number {
    return this.urgentOpenDedup().length;
  }

  urgentOpenOrders(): WorkOrder[] {
    return this.urgentOpenDedup();
  }

  /** 该测点是否存在未闭环紧急工单（监测页统计卡用，与置顶栏同口径） */
  hasUrgentOpen(pointId: string): boolean {
    for (let i = 0; i < this.orders.length; i++) {
      const o: WorkOrder = this.orders[i];
      if (o.pointId === pointId && o.level >= 3 &&
        (o.status === 'unclaimed' || o.status === 'processing' || o.status === 'review')) {
        return true;
      }
    }
    return false;
  }

  /** 该测点是否存在未闭环的一般（危险/注意）工单 */
  hasNonUrgentOpen(pointId: string): boolean {
    for (let i = 0; i < this.orders.length; i++) {
      const o: WorkOrder = this.orders[i];
      if (o.pointId === pointId && o.level < 3 &&
        (o.status === 'unclaimed' || o.status === 'processing' || o.status === 'review')) {
        return true;
      }
    }
    return false;
  }

  /** 认领工单 */
  claim(id: string, user: string): boolean {
    const o: WorkOrder | undefined = this.getById(id);
    if (o === undefined || o.status !== 'unclaimed') {
      return false;
    }
    o.status = 'processing';
    o.claimedBy = user;
    o.claimedTs = Date.now();
    this.log(o, user, `认领工单（主处理人：${user}）`, '认领');
    this.persist();
    this.emit();
    return true;
  }

  /** 转派（保留订阅跟进）/ 移交（完全转交，不再接收通知） */
  transferOrder(id: string, to: string, user: string, full: boolean): void {
    const o: WorkOrder | undefined = this.getById(id);
    if (o === undefined) {
      return;
    }
    const from: string = o.claimedBy === '' ? '（未认领）' : o.claimedBy;
    o.claimedBy = to;
    if (o.status === 'unclaimed') {
      o.status = 'processing';
      o.claimedTs = Date.now();
    }
    this.log(o, user, full
      ? `移交给 ${to}（完全转交，原处理人不再接收通知，由 ${from} 转出）`
      : `转派给 ${to}（保留订阅跟进，由 ${from} 转出）`, full ? '移交' : '转派');
    messageService.push('转派', `${full ? '移交' : '转派'}通知 · ${o.id}`,
      `${o.pointId} 已${full ? '移交' : '转派'}给 ${to}`, o.id);
    this.persist();
    this.emit();
  }

  addMessageEntry(id: string, actor: string, text: string): void {
    const o: WorkOrder | undefined = this.getById(id);
    if (o === undefined) {
      return;
    }
    o.messages.push({ ts: Date.now(), actor: actor, text: text });
    this.log(o, actor, `留言：${text}`, '留言');
    this.persist();
    this.emit();
  }

  addCollab(id: string, user: string): void {
    const o: WorkOrder | undefined = this.getById(id);
    if (o === undefined) {
      return;
    }
    for (let i = 0; i < o.assignees.length; i++) {
      if (o.assignees[i] === user) {
        return;
      }
    }
    o.assignees.push(user);
    this.log(o, user, `${user} 加入协同处置`, '认领');
    this.persist();
    this.emit();
  }

  /** 优先级调整（主管权限），记录写入日志 */
  adjustPriority(id: string, delta: number, user: string): void {
    const o: WorkOrder | undefined = this.getById(id);
    if (o === undefined) {
      return;
    }
    const p: number = Math.max(1, Math.min(3, o.priority + delta));
    if (p !== o.priority) {
      const from: string = priorityName(o.priority);
      o.priority = p;
      this.log(o, user, `优先级由${from}调整为${priorityName(p)}`, '优先级');
      this.persist();
      this.emit();
    }
  }

  /** 主处理人提交闭环 → 待主管审核 */
  submitAction(id: string, conclusion: string, action: string, photos: number, user: string): void {
    const o: WorkOrder | undefined = this.getById(id);
    if (o === undefined) {
      return;
    }
    o.status = 'review';
    o.conclusion = conclusion;
    o.action = action;
    o.actionTs = Date.now();
    o.photos = photos;
    o.submitter = user;
    o.submittedTs = Date.now();
    this.log(o, user, `提交处置结论「${conclusion}」，等待主管审核归档`, '提交');
    messageService.push('闭环', `处置提交待审核 · ${o.id}`,
      `${o.pointId} 由 ${user} 提交处置，等待审核`, o.id);
    this.persist();
    this.emit();
  }

  /** 提交后、归档前，提交人可撤回重填 */
  withdraw(id: string, user: string): void {
    const o: WorkOrder | undefined = this.getById(id);
    if (o === undefined || o.status !== 'review' || o.submitter !== user) {
      return;
    }
    o.status = 'processing';
    o.withdrawnCount++;
    this.log(o, user, '撤回已提交的处置，退回重填', '撤回');
    this.persist();
    this.emit();
  }

  /** 主管审核：通过归档 / 驳回退回补充材料 */
  reviewOrder(id: string, approve: boolean, result: string, user: string): void {
    const o: WorkOrder | undefined = this.getById(id);
    if (o === undefined || o.status !== 'review') {
      return;
    }
    if (!approve) {
      o.status = 'processing';
      o.rejectedReason = result;
      o.rejectTs = Date.now();
      this.log(o, user, `驳回：${result}（退回主处理人补充材料）`, '驳回');
      messageService.push('闭环', `工单被驳回 · ${o.id}`,
        `${o.pointId} 被 ${user} 驳回：${result}`, o.id);
      this.persist();
      this.emit();
      return;
    }
    o.status = o.conclusion === '误报' ? 'false_alarm' : 'closed';
    o.result = result;
    o.archivist = user;
    o.archivedTs = Date.now();
    this.log(o, user, `审核通过并归档（${o.status === 'false_alarm' ? '误报归档' : '已闭环'}）`, '审核');
    messageService.push('闭环', `工单已归档 · ${o.id}`,
      `${o.pointId} 由 ${user} 审核归档`, o.id);
    this.active.delete(o.pointId);
    this.persist();
    this.emit();
  }

  /** 手动发起工单（监测页【创建待办工单】/ 巡检发现隐患） */
  createManual(m: Measurement, user: string, linkedPatrolId: string): WorkOrder {
    const activeOrder: WorkOrder | undefined = this.active.get(m.pointId);
    if (activeOrder !== undefined &&
      (activeOrder.status === 'unclaimed' || activeOrder.status === 'processing' || activeOrder.status === 'review')) {
      if (activeOrder.patrolTaskId === '') {
        activeOrder.patrolTaskId = linkedPatrolId;
      }
      this.log(activeOrder, user, '巡检/人工现场上报已合并到该测点现有进行中工单', '合并');
      this.persist();
      this.emit();
      return activeOrder;
    }
    this.seq++;
    const lv: number = Math.max(1, this.evalLevel(m));
    const o: WorkOrder = this.makeOrder(`A${this.seq}`, m, lv, Date.now());
    o.log[0] = {
      ts: Date.now(), actor: user,
      text: `巡检/人工现场上报发起${levelName(lv)}工单`, kind: '手动发起'
    };
    o.patrolTaskId = linkedPatrolId;
    this.orders.unshift(o);
    this.active.set(m.pointId, o);
    this.lastAlarmTs.set(m.pointId, o.lastTs);
    this.persist();
    this.emit();
    return o;
  }

  /** 测点历史工单 */
  byPoint(pointId: string): WorkOrder[] {
    const out: WorkOrder[] = [];
    for (let i = 0; i < this.orders.length; i++) {
      if (this.orders[i].pointId === pointId) {
        out.push(this.orders[i]);
      }
    }
    return out;
  }

  /** 登记已读人员（打开详情即标记，避免多人重复出警） */
  markRead(id: string, user: string): void {
    const o: WorkOrder | undefined = this.getById(id);
    if (o === undefined) {
      return;
    }
    for (let i = 0; i < o.readers.length; i++) {
      if (o.readers[i] === user) {
        return;
      }
    }
    o.readers.push(user);
    this.persist();
    this.emit();
  }

  // ---------------- 超时分级预警（文档 Tab2 板块F） ----------------

  checkTimeouts(): void {
    let changed: boolean = false;
    const now: number = Date.now();
    for (let i = 0; i < this.orders.length; i++) {
      const o: WorkOrder = this.orders[i];
      if (o.status !== 'unclaimed') {
        continue;
      }
      const age: number = now - o.firstTs;
      if (o.level >= 3) {
        if (o.timeoutStage < 2 && age > 45 * 60000) {
          o.timeoutStage = 2;
          this.log(o, '系统', '紧急工单持续无响应，已自动升级推送更高层级管理人员', '超时');
          messageService.push('升级', `工单已升级推送 · ${o.id}`,
            `${o.pointId} 紧急工单持续无响应，已升级至更高层级`, o.id, true);
          changed = true;
        } else if (o.timeoutStage < 1 && age > 30 * 60000) {
          o.timeoutStage = 1;
          this.log(o, '系统', '紧急工单超 30 分钟未认领，已提醒当班主管', '超时');
          messageService.push('超时', `紧急工单超时未认领 · ${o.id}`,
            `${o.pointId} 超 30 分钟未认领，已提醒当班主管`, o.id, true);
          changed = true;
        }
      } else if (o.timeoutStage < 1 && age > 4 * 3600000) {
        o.timeoutStage = 1;
        this.log(o, '系统', '一般工单 4 小时无进展，已推送主管提醒', '超时');
        messageService.push('超时', `一般工单无进展 · ${o.id}`,
          `${o.pointId} 4 小时无进展，已提醒主管`, o.id);
        changed = true;
      }
    }
    if (changed) {
      this.persist();
      this.emit();
    }
  }

  // ---------------- 订阅 ----------------

  subscribe(cb: OrderListener): number {
    this.handleSeq++;
    this.listeners.set(this.handleSeq, cb);
    cb(this.orders.slice());
    return this.handleSeq;
  }

  unsubscribe(handle: number): void {
    this.listeners.delete(handle);
  }

  private emit(): void {
    const keys: number[] = Array.from(this.listeners.keys());
    for (let i = 0; i < keys.length; i++) {
      const cb: OrderListener | undefined = this.listeners.get(keys[i]);
      if (cb !== undefined) {
        cb(this.orders.slice());
      }
    }
    this.persist();
  }


}

export const orderService: OrderService = new OrderService();
