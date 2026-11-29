/**
 * 消息服务 —— 待办页铃铛通知中心
 *
 * 文档 Tab2 板块D、Tab3 板块D：新告警 / 转派移交 / 工单闭环 / 巡检提醒 / 超时预警 / 告警升级 / 公告。
 * 归属：B
 */

import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { notificationManager } from '@kit.NotificationKit';

const STORE_FILE: string = 'campus_health_store';
const STORE_KEY: string = 'messages_v1';

export interface AppMessage {
  id: string;
  ts: number;
  kind: string;      // 新告警 / 转派 / 闭环 / 巡检 / 超时 / 升级 / 公告
  title: string;
  body: string;
  orderId: string;   // 点击跳转工单详情；公告为空
  read: boolean;
}

export type MsgListener = (list: AppMessage[]) => void;

class MessageService {
  private store: preferences.Preferences | null = null;
  private notificationContext: common.Context | null = null;
  private list: AppMessage[] = [];
  private listeners: Map<number, MsgListener> = new Map<number, MsgListener>();
  private handleSeq: number = 0;
  private seq: number = 0;
  private notificationPermissionRequested: boolean = false;

  init(ctx: common.Context): void {
    this.notificationContext = ctx;
    try {
      this.store = preferences.getPreferencesSync(ctx, { name: STORE_FILE });
      const raw: string = this.store.getSync(STORE_KEY, '') as string;
      if (raw.length > 0) {
        this.list = JSON.parse(raw) as AppMessage[];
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

  /** 首次安装的消息种子 */
  private seed(): void {
    const now: number = Date.now();
    const push = (minsAgo: number, kind: string, title: string, body: string, orderId: string, read: boolean): void => {
      this.seq++;
      this.list.unshift({
        id: `M${this.seq}`, ts: now - minsAgo * 60000, kind: kind,
        title: title, body: body, orderId: orderId, read: read
      });
    };
    push(38, '超时', '紧急工单超时未认领', 'SS-1-F03-W02 裂缝紧急工单超 30 分钟未认领，已提醒当班主管', 'A4', false);
    push(52, '升级', '工单已升级推送', 'JX-A-F03-W01 倾角紧急工单持续无响应，已升级至更高层级管理人员', 'A5', false);
    push(96, '巡检', '复查任务待执行', 'A 座教学楼 3F 倾角测点复查任务今日到期', '', true);
    push(180, '闭环', '工单已审核归档', 'TSG-F02-W01 倾角工单复验通过，已归档入台账', 'A6', true);
    push(300, '公告', '系统公告：本周三夜间检修', '本周三 22:00-23:30 南向网关检修，期间数据可能中断，请知悉', '', true);
  }

  private persist(): void {
    if (this.store === null) {
      return;
    }
    try {
      this.store.putSync(STORE_KEY, JSON.stringify(this.list.slice(0, 200)));
      this.store.flush().catch(() => {});
    } catch (_) {
    }
  }

  push(kind: string, title: string, body: string, orderId: string, systemNotification: boolean = false): void {
    this.seq++;
    const message: AppMessage = {
      id: `M${this.seq}`, ts: Date.now(), kind: kind,
      title: title, body: body, orderId: orderId, read: false
    };
    this.list.unshift(message);
    if (this.list.length > 200) {
      this.list.length = 200;
    }
    this.persist();
    this.emit();
    if (systemNotification) {
      this.publishSystemNotification(message);
    }
  }

  private publishSystemNotification(message: AppMessage): void {
    notificationManager.isNotificationEnabled().then((enabled: boolean) => {
      if (enabled) {
        this.publishNotification(message);
        return;
      }
      if (this.notificationPermissionRequested) {
        return;
      }
      this.notificationPermissionRequested = true;
      const context: common.Context | null = this.notificationContext;
      if (context === null) {
        console.error('Cannot request notification permission without an ability context.');
        return;
      }
      notificationManager.requestEnableNotification(context as common.UIAbilityContext).then(() => {
        this.publishNotification(message);
      }).catch((error: Error) => {
        console.error(`Notification permission request failed: ${error.message}`);
      });
    }).catch((error: Error) => {
      console.error(`Failed to check notification permission: ${error.message}`);
    });
  }

  private publishNotification(message: AppMessage): void {
    const numericId: number = Number(message.id.substring(1));
    notificationManager.publish({
      id: numericId,
      notificationSlotType: notificationManager.SlotType.SERVICE_INFORMATION,
      content: {
        notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
        normal: { title: message.title, text: message.body }
      }
    }).catch((error: Error) => {
      console.error(`Failed to publish system notification: ${error.message}`);
    });
  }

  all(): AppMessage[] {
    return this.list.slice();
  }

  unreadCount(): number {
    let n: number = 0;
    for (let i = 0; i < this.list.length; i++) {
      if (!this.list[i].read) {
        n++;
      }
    }
    return n;
  }

  markRead(id: string): void {
    for (let i = 0; i < this.list.length; i++) {
      if (this.list[i].id === id) {
        this.list[i].read = true;
        break;
      }
    }
    this.persist();
    this.emit();
  }

  markAllRead(): void {
    for (let i = 0; i < this.list.length; i++) {
      this.list[i].read = true;
    }
    this.persist();
    this.emit();
  }

  subscribe(cb: MsgListener): number {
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
      const cb: MsgListener | undefined = this.listeners.get(keys[i]);
      if (cb !== undefined) {
        cb(this.list.slice());
      }
    }
  }
}

export const messageService: MessageService = new MessageService();
