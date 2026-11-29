/**
 * 待办页 —— 告警工单协同处理中心（文档 Tab2）
 *
 * 板块A 状态标签 / 板块B 工单列表（认领·转派·移交·已读标识·告警降噪）/
 * 板块D 消息铃铛入口 / 板块E 巡检任务 / 板块F 超时分级预警。
 *
 * 归属：C
 */

import { RepoFactory } from '../data/RepoFactory';
import {
  Measurement, MeasurementQuery, buildingName, displayNameOf, displayPointId
} from '../data/IMeasurementRepo';
import { WorkOrder, orderService, statusName, typeName, levelName, priorityName } from '../service/OrderService';
import { patrolService, PatrolTask } from '../service/PatrolService';
import { messageService } from '../service/MessageService';
import { userService, Account } from '../service/UserService';
import { pal, Pal } from '../common/Theme';
import { PhotoPageHeader } from '../common/PhotoPageHeader';
import { isKeyPoint } from '../common/PointMeta';
import { promptAction } from '@kit.ArkUI';

@Component
export struct TodoView {
  @Prop themeVersion: number = 0;
  @Prop @Watch('onActiveChange') active: boolean = false;
  onOpenOrder: (id: string) => void = () => {};
  onOpenMessages: () => void = () => {};

  @State orders: WorkOrder[] = [];
  @State patrols: PatrolTask[] = [];
  @State filter: string = '全部';
  @State dFilter: string = '全部';
  @State dSearch: string = '';
  @State searchText: string = '';
  @State dBuilding: string = '全部';
  @State buildingFilter: string = '全部';
  @State dFloor: string = '全部';
  @State floorFilter: string = '全部';
  @State dRange: string = '全部';
  @State rangeFilter: string = '全部';
  @State dLevel: string = '全部';
  @State levelFilter: string = '全部';
  @State dGroup: string = '全部';
  @State groupFilter: string = '全部';
  @State dCause: string = '全部';
  @State causeFilter: string = '全部';
  @State showMoreFilters: boolean = false;
  @State transferId: string = '';
  @State checkinId: string = '';
  @State checkinRecord: string = '';
  @State checkinRisk: boolean = false;
  @State checkinPhotos: number = 0;
  @State unread: number = 0;
  @State ver: number = 0;

  private orderHandle: number = -1;
  private patrolHandle: number = -1;
  private msgHandle: number = -1;

  private themePal(): Pal {
    const version: number = this.themeVersion;
    return version >= 0 ? pal() : new Pal();
  }

  aboutToAppear(): void {
    this.orderHandle = orderService.subscribe((list: WorkOrder[]) => {
      if (!this.active) {
        return;
      }
      this.orders = list;
      this.ver++;
    });
    this.patrolHandle = patrolService.subscribe(() => {
      if (!this.active) {
        return;
      }
      this.patrols = patrolService.all();
      this.ver++;
    });
    this.msgHandle = messageService.subscribe(() => {
      if (this.active) {
        this.unread = messageService.unreadCount();
      }
    });
  }

  private onActiveChange(): void {
    if (!this.active) {
      return;
    }
    this.orders = orderService.all();
    this.patrols = patrolService.all();
    this.unread = messageService.unreadCount();
    this.ver++;
  }

  aboutToDisappear(): void {
    orderService.unsubscribe(this.orderHandle);
    patrolService.unsubscribe(this.patrolHandle);
    messageService.unsubscribe(this.msgHandle);
  }

  private me(): string {
    const a = userService.me();
    return a === undefined ? '' : a.name;
  }

  private fmt(ts: number): string {
    const d: Date = new Date(ts);
    const two = (n: number): string => n < 10 ? `0${n}` : `${n}`;
    const now: Date = new Date();
    const hm: string = `${two(d.getHours())}:${two(d.getMinutes())}`;
    if (d.getDate() === now.getDate() && d.getMonth() === now.getMonth()) {
      return hm;
    }
    const y: Date = new Date(now.getTime() - 86400000);
    if (d.getDate() === y.getDate() && d.getMonth() === y.getMonth()) {
      return `昨天 ${hm}`;
    }
    return `${d.getMonth() + 1}-${two(d.getDate())} ${hm}`;
  }

  private counts(): number[] {
    const c: number[] = [0, 0, 0, 0, 0];
    for (let i = 0; i < this.orders.length; i++) {
      const s: string = this.orders[i].status;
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

  private inRange(ts: number, range: string): boolean {
    const now: number = Date.now();
    if (range === '今天') {
      const start: Date = new Date();
      start.setHours(0, 0, 0, 0);
      return ts >= start.getTime();
    }
    if (range === '近 7 天') {
      return ts >= now - 7 * 86400000;
    }
    if (range === '近 30 天') {
      return ts >= now - 30 * 86400000;
    }
    return true;
  }

  private matchCount(o: WorkOrder): number {
    let matches: number = 0;
    if (this.searchText.trim().length > 0) {
      const key: string = this.searchText.trim().toLowerCase();
      const location: string =
        `${buildingName(o.buildingId)} ${o.buildingId} ${o.floor}F ${o.pointId} ${o.id}`.toLowerCase();
      if (location.includes(key)) matches++;
    }
    if (this.rangeFilter !== '全部' && this.inRange(o.firstTs, this.rangeFilter)) matches++;
    if (this.buildingFilter !== '全部' && buildingName(o.buildingId) === this.buildingFilter) matches++;
    if (this.floorFilter !== '全部' && o.floor === Number(this.floorFilter.replace('F', ''))) matches++;
    if ((this.filter === '待处理' &&
      (o.status === 'unclaimed' || o.status === 'processing' || o.status === 'review')) ||
      (this.filter === '未认领' && o.status === 'unclaimed') ||
      (this.filter === '处理中' && o.status === 'processing') ||
      (this.filter === '待审核' && o.status === 'review') ||
      (this.filter === '已闭环' && o.status === 'closed') ||
      (this.filter === '误报归档' && o.status === 'false_alarm')) matches++;
    if ((this.groupFilter === '重点结构组' && isKeyPoint(o.pointId)) ||
      (this.groupFilter === '普通测点组' && !isKeyPoint(o.pointId))) matches++;
    if (this.levelFilter !== '全部' && levelName(o.level) === this.levelFilter) matches++;
    if (this.causeFilter !== '全部' && this.causeForOrder(o) === this.causeFilter) matches++;
    return matches;
  }

  private causeForOrder(o: WorkOrder): string {
    if (o.type === 'tilt') return '大风扰动';
    if (o.type === 'vibration') return '车辆震动';
    if (o.type === 'crack') return '结构形变';
    return '供电不稳';
  }

  private hasActiveFilters(): boolean {
    return this.searchText.trim().length > 0 || this.rangeFilter !== '全部' ||
      this.buildingFilter !== '全部' || this.floorFilter !== '全部' || this.filter !== '全部' ||
      this.groupFilter !== '全部' || this.levelFilter !== '全部' || this.causeFilter !== '全部';
  }

  private filtered(): WorkOrder[] {
    const out: WorkOrder[] = [];
    for (let i = 0; i < this.orders.length; i++) {
      const o: WorkOrder = this.orders[i];
      if (this.rangeFilter !== '全部' && !this.inRange(o.firstTs, this.rangeFilter)) continue;
      if (this.matchCount(o) > 0 || !this.hasActiveFilters()) out.push(o);
    }
    out.sort((a: WorkOrder, b: WorkOrder) => {
      const hits: number = this.matchCount(b) - this.matchCount(a);
      if (hits !== 0) return hits;
      if (a.level !== b.level) return b.level - a.level;
      if (a.priority !== b.priority) return b.priority - a.priority;
      return b.firstTs - a.firstTs;
    });
    return out;
  }

  private activeFilterCount(): number {
    let count: number = 0;
    if (this.dSearch.trim().length > 0) count++;
    if (this.dRange !== '全部') count++;
    if (this.dBuilding !== '全部') count++;
    if (this.dFloor !== '全部') count++;
    if (this.dFilter !== '全部') count++;
    if (this.dGroup !== '全部') count++;
    if (this.dLevel !== '全部') count++;
    if (this.dCause !== '全部') count++;
    return count;
  }

  private applyFilters(): void {
    this.searchText = this.dSearch;
    this.rangeFilter = this.dRange;
    this.buildingFilter = this.dBuilding;
    this.floorFilter = this.dFloor;
    this.filter = this.dFilter;
    this.groupFilter = this.dGroup;
    this.levelFilter = this.dLevel;
    this.causeFilter = this.dCause;
    this.transferId = '';
  }

  private clearFilters(): void {
    this.dSearch = '';
    this.dRange = '全部';
    this.dBuilding = '全部';
    this.dFloor = '全部';
    this.dFilter = '全部';
    this.dGroup = '全部';
    this.dLevel = '全部';
    this.dCause = '全部';
    this.applyFilters();
  }

  private chooseFilter(key: string, value: string): void {
    if (key === 'building') this.dBuilding = value;
    else if (key === 'floor') this.dFloor = value;
    else if (key === 'range') this.dRange = value;
    else if (key === 'group') this.dGroup = value;
    else if (key === 'level') this.dLevel = value;
    else this.dCause = value;
  }

  private draftFilterValue(key: string): string {
    if (key === 'building') return this.dBuilding;
    if (key === 'floor') return this.dFloor;
    if (key === 'range') return this.dRange;
    if (key === 'group') return this.dGroup;
    if (key === 'level') return this.dLevel;
    return this.dCause;
  }

  @Builder
  quickFilterRow(label: string, key: string, options: string[]) {
    Row({ space: 6 }) {
      Text(label)
        .fontSize(9)
        .fontColor(this.themePal().muted)
        .width(42)
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(options, (value: string) => {
          Text(value)
            .fontSize(9)
            .fontColor(this.draftFilterValue(key) === value ? Color.White : this.themePal().ink3)
            .backgroundColor(this.draftFilterValue(key) === value ? this.themePal().blue : this.themePal().soft)
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .borderRadius(8)
            .margin({ right: 4, bottom: 3 })
            .onClick(() => {
              this.chooseFilter(key, value);
            })
        }, (value: string) => `${key}_${value}_${this.draftFilterValue(key) === value}`)
      }
      .layoutWeight(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
  }

  @Builder
  taskLocator() {
    Column({ space: 7 }) {
      Row() {
        Text('任务快速定位')
          .fontSize(12)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.themePal().ink)
        Blank()
        Text(`${this.filtered().length} 条任务`)
          .fontSize(9)
          .fontColor(this.themePal().blue)
        Text('清除')
          .fontSize(9)
          .fontColor(this.activeFilterCount() > 0 ? this.themePal().red : this.themePal().faint)
          .margin({ left: 8 })
          .onClick(() => {
            this.clearFilters();
          })
      }
      .width('100%')

      TextInput({ placeholder: '测点编号、工单编号、建筑或楼层', text: this.dSearch })
        .fontSize(11)
        .fontColor(this.themePal().ink)
        .placeholderColor(this.themePal().muted)
        .height(36)
        .backgroundColor(this.themePal().soft)
        .borderRadius(9)
        .onChange((value: string) => {
          this.dSearch = value;
        })

      this.statusTabs()
      this.quickFilterRow('建筑', 'building', ['全部', 'A 座教学楼', 'B 座教学楼', '1 号寝室楼', '2 号寝室楼', '第一餐厅', '图书馆'])
      this.quickFilterRow('楼层', 'floor', ['全部', '1F', '2F', '3F', '4F', '5F', '6F'])

      Row() {
        Text(this.showMoreFilters ? '收起更多筛选 －' : '更多筛选条件 ＋')
          .fontSize(9)
          .fontColor(this.themePal().blue)
          .onClick(() => {
            this.showMoreFilters = !this.showMoreFilters;
          })
        Blank()
        Text(`已选 ${this.activeFilterCount()} 项`)
          .fontSize(8)
          .fontColor(this.themePal().muted)
      }
      .width('100%')

      if (this.showMoreFilters) {
        this.quickFilterRow('时间', 'range', ['全部', '今天', '近 7 天', '近 30 天'])
        this.quickFilterRow('等级', 'level', ['全部', '注意', '危险', '紧急'])
        this.quickFilterRow('分组', 'group', ['全部', '重点结构组', '普通测点组'])
        this.quickFilterRow('原因', 'cause', ['全部', '大风扰动', '车辆震动', '结构形变', '供电不稳'])
      }

      Row() {
        Blank()
        Button('确定筛选')
          .height(30)
          .fontSize(10)
          .fontColor(Color.White)
          .backgroundColor(this.themePal().blue)
          .borderRadius(8)
          .onClick(() => {
            this.applyFilters();
          })
      }
      .width('100%')
    }
    .width('100%')
    .margin({ left: 12, right: 12, top: 6, bottom: 4 })
    .padding(12)
    .backgroundColor(this.themePal().card)
    .borderRadius(14)
    .border({ width: 1, color: this.themePal().line })
    .alignItems(HorizontalAlign.Start)
  }

  private colorOf(key: string): string {
    const p = this.themePal();
    if (key === 'red') {
      return p.red;
    }
    if (key === 'orange') {
      return p.orange;
    }
    if (key === 'amber') {
      return p.amber;
    }
    if (key === 'mint') {
      return p.mint;
    }
    if (key === 'blue') {
      return p.blue;
    }
    return p.muted;
  }

  private levelColor(lv: number): string {
    if (lv >= 3) {
      return this.themePal().red;
    }
    if (lv === 2) {
      return this.themePal().orange;
    }
    return this.themePal().amber;
  }

  private recipients(): Account[] {
    const all: Account[] = userService.list();
    const out: Account[] = [];
    for (let i = 0; i < all.length; i++) {
      out.push(all[i]);
    }
    return out;
  }

  // ---------------- 板块A 状态标签 ----------------

  @Builder
  statusTabs() {
    Flex({ wrap: FlexWrap.Wrap }) {
      ForEach(['全部', '待处理', '未认领', '处理中', '待审核', '已闭环', '误报归档'], (s: string) => {
        Text(this.dFilter === s ? s : `${s} ${this.tabCount(s)}`)
          .fontSize(9)
          .fontColor(this.dFilter === s ? Color.White : this.themePal().muted)
          .backgroundColor(this.dFilter === s ? this.themePal().mint : this.themePal().soft)
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
          .margin({ right: 4, bottom: 3 })
          .borderRadius(13)
          .border({ width: 1, color: this.dFilter === s ? this.themePal().mint : this.themePal().line })
          .onClick(() => {
            this.dFilter = s;
          })
      }, (s: string) => s)
    }
    .width('100%')
  }

  private tabCount(s: string): number {
    const c: number[] = this.counts();
    if (s === '未认领') {
      return c[0];
    }
    if (s === '待处理') {
      return c[0] + c[1] + c[2];
    }
    if (s === '处理中') {
      return c[1];
    }
    if (s === '待审核') {
      return c[2];
    }
    if (s === '已闭环') {
      return c[3];
    }
    if (s === '误报归档') {
      return c[4];
    }
    return this.orders.length;
  }

  // ---------------- 转派 / 移交 ----------------

  @Builder
  transferPanel() {
    Column({ space: 8 }) {
      Row() {
        Text('转派 / 移交工单')
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.themePal().ink)
        Blank()
        Text('✕')
          .fontSize(12)
          .fontColor(this.themePal().muted)
          .onClick(() => {
            this.transferId = '';
          })
      }
      .width('100%')

      Text('转派：对方主处理，你保留订阅跟进；移交：完全转交，你不再接收通知')
        .fontSize(8)
        .fontColor(this.themePal().faint)
        .width('100%')

      ForEach(this.recipients(), (a: Account) => {
        Row() {
          Text(a.name)
            .fontSize(10)
            .fontColor(this.themePal().ink)
            .layoutWeight(1)
          Text('转派')
            .fontSize(9)
            .fontColor(this.themePal().blue)
            .backgroundColor(this.themePal().blueSoft)
            .padding({ left: 8, right: 8, top: 3, bottom: 3 })
            .borderRadius(6)
            .margin({ right: 6 })
            .onClick(() => {
              orderService.transferOrder(this.transferId, a.name, this.me(), false);
              promptAction.showToast({ message: `已转派给 ${a.name}` });
              this.transferId = '';
            })
          Text('移交')
            .fontSize(9)
            .fontColor(this.themePal().orange)
            .backgroundColor(this.themePal().orangeSoft)
            .padding({ left: 8, right: 8, top: 3, bottom: 3 })
            .borderRadius(6)
            .onClick(() => {
              orderService.transferOrder(this.transferId, a.name, this.me(), true);
              promptAction.showToast({ message: `已移交给 ${a.name}` });
              this.transferId = '';
            })
        }
        .width('100%')
        .padding(8)
        .backgroundColor(this.themePal().soft)
        .borderRadius(8)
      }, (a: Account) => a.id)
    }
    .width('100%')
    .margin({ left: 12, right: 12, top: 6 })
    .padding(12)
    .backgroundColor(this.themePal().card)
    .borderRadius(12)
    .border({ width: 1, color: this.themePal().blue })
  }

  // ---------------- 板块B 工单条目 ----------------

  @Builder
  orderRow(o: WorkOrder) {
    Column({ space: 6 }) {
      Row({ space: 6 }) {
        Text(levelName(o.level))
          .fontSize(8)
          .fontColor(o.level >= 3 ? Color.White : this.themePal().ink3)
          .backgroundColor(this.levelColor(o.level))
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .borderRadius(5)
        Text(displayNameOf(o.pointId, o.type, o.source))
          .fontSize(12)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.themePal().ink)
        Text(`优先级${priorityName(o.priority)}`)
          .fontSize(8)
          .fontColor(o.priority >= 3 ? this.themePal().red : this.themePal().muted)
        if (this.hasActiveFilters()) {
          Text(`匹配 ${this.matchCount(o)} 项`)
            .fontSize(8)
            .fontColor(this.themePal().blue)
        }
        if (o.interference) {
          Text('疑似干扰告警')
            .fontSize(8)
            .fontColor(this.themePal().purple)
            .backgroundColor(this.themePal().purpleSoft)
            .padding({ left: 5, right: 5, top: 2, bottom: 2 })
            .borderRadius(4)
        }
        Blank()
        Text(statusName(o.status))
          .fontSize(8)
          .fontColor(o.status === 'unclaimed' ? Color.White : this.themePal().ink3)
          .backgroundColor(o.status === 'unclaimed' ? this.levelColor(o.level) : this.themePal().soft)
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .borderRadius(5)
      }
      .width('100%')

      Text(`${buildingName(o.buildingId)} · ${o.floor}F · ${typeName(o.type)} ${o.value}${o.unit}`)
        .fontSize(10)
        .fontColor(this.themePal().ink3)
        .width('100%')

      Row() {
        Text(`发生 ${this.fmt(o.firstTs)}`)
          .fontSize(9)
          .fontColor(this.themePal().muted)
        if (o.status !== 'unclaimed') {
          Text(` · 主处理人 ${o.claimedBy}`)
            .fontSize(9)
            .fontColor(this.themePal().muted)
        }
        Blank()
        if (o.timeoutStage === 2) {
          Text('已升级推送')
            .fontSize(8)
            .fontColor(Color.White)
            .backgroundColor(this.themePal().red)
            .padding({ left: 5, right: 5, top: 2, bottom: 2 })
            .borderRadius(4)
        } else if (o.timeoutStage === 1) {
          Text(o.level >= 3 ? '超时·已提醒主管' : '超时·已提醒')
            .fontSize(8)
            .fontColor(this.themePal().orange)
            .backgroundColor(this.themePal().orangeSoft)
            .padding({ left: 5, right: 5, top: 2, bottom: 2 })
            .borderRadius(4)
        }
      }
      .width('100%')

      if (o.readers.length > 0) {
        Text(`已读：${o.readers.join('、')}${o.status === 'unclaimed' ? '（避免重复出警）' : ''}`)
          .fontSize(8)
          .fontColor(this.themePal().faint)
          .width('100%')
      }

      Row({ space: 8 }) {
        if (o.status === 'unclaimed') {
          Button('认领')
            .fontSize(9)
            .height(26)
            .padding({ left: 10, right: 10 })
            .fontColor(Color.White)
            .backgroundColor(this.themePal().mint)
            .borderRadius(8)
            .onClick(() => {
              if (orderService.claim(o.id, this.me())) {
                promptAction.showToast({ message: `已认领 ${o.id}，全员同步显示"已被${this.me()}认领"` });
              } else {
                promptAction.showToast({ message: '工单已被他人认领' });
              }
            })
          Button('转派/移交')
            .fontSize(9)
            .height(26)
            .padding({ left: 10, right: 10 })
            .fontColor(this.themePal().blue)
            .backgroundColor(this.themePal().blueSoft)
            .borderRadius(8)
            .onClick(() => {
              this.transferId = o.id;
            })
        }
        Blank()
        Text('查看详情 ›')
          .fontSize(10)
          .fontColor(this.themePal().blue)
          .onClick(() => {
            orderService.markRead(o.id, this.me());
            this.onOpenOrder(o.id);
          })
      }
      .width('100%')
    }
    .width('100%')
    .padding(11)
    .backgroundColor(o.level >= 3 && o.status !== 'closed' && o.status !== 'false_alarm' ? this.themePal().redSoft : this.themePal().card)
    .borderRadius(12)
    .border({
      width: 1,
      color: o.level >= 3 && o.status !== 'closed' && o.status !== 'false_alarm' ? this.themePal().red : this.themePal().line
    })
    .onClick(() => {
      orderService.markRead(o.id, this.me());
      this.onOpenOrder(o.id);
    })
  }

  // ---------------- 板块E 巡检任务 ----------------

  @Builder
  checkinPanel() {
    Column({ space: 8 }) {
      Row() {
        Text('巡检打卡')
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.themePal().ink)
        Blank()
        Text('✕')
          .fontSize(12)
          .fontColor(this.themePal().muted)
          .onClick(() => {
            this.checkinId = '';
          })
      }
      .width('100%')

      Row({ space: 8 }) {
        Text('现场状态：')
          .fontSize(10)
          .fontColor(this.themePal().muted)
        Text(this.checkinRisk ? '发现隐患' : '一切正常')
          .fontSize(9)
          .fontColor(this.checkinRisk ? Color.White : this.themePal().mint)
          .backgroundColor(this.checkinRisk ? this.themePal().red : this.themePal().mintSoft)
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .borderRadius(6)
          .onClick(() => {
            this.checkinRisk = !this.checkinRisk;
          })
        Blank()
        Text(`照片 ${this.checkinPhotos} 张`)
          .fontSize(9)
          .fontColor(this.themePal().muted)
        Text('＋')
          .fontSize(12)
          .fontColor(this.themePal().blue)
          .onClick(() => {
            this.checkinPhotos++;
          })
      }
      .width('100%')

      TextInput({ placeholder: '填写巡检记录（现场观察、复测数据…）', text: this.checkinRecord })
        .fontSize(10)
        .height(56)
        .backgroundColor(this.themePal().soft)
        .onChange((v: string) => {
          this.checkinRecord = v;
        })

      Button('完成打卡')
        .width('100%')
        .height(34)
        .fontSize(11)
        .fontColor(Color.White)
        .backgroundColor(this.themePal().mint)
        .borderRadius(10)
        .onClick(() => {
          patrolService.checkIn(this.checkinId, this.checkinRecord, this.checkinPhotos, this.checkinRisk);
          if (this.checkinRisk) {
            this.createRiskOrder(this.checkinId);
          }
          promptAction.showToast({
            message: this.checkinRisk ? '打卡完成，已自动新建关联告警工单' : '打卡完成，记录已绑定测点'
          });
          this.checkinId = '';
          this.checkinRecord = '';
          this.checkinPhotos = 0;
          this.checkinRisk = false;
        })
    }
    .width('100%')
    .margin({ left: 12, right: 12 })
    .padding(12)
    .backgroundColor(this.themePal().card)
    .borderRadius(12)
    .border({ width: 1, color: this.themePal().mint })
  }

  /** 复检发现隐患 → 直接新建关联工单 */
  private createRiskOrder(patrolId: string): void {
    let pointId: string = '';
    const list: PatrolTask[] = patrolService.all();
    for (let i = 0; i < list.length; i++) {
      if (list[i].id === patrolId) {
        pointId = list[i].pointId;
        break;
      }
    }
    if (pointId.length === 0) {
      return;
    }
    RepoFactory.get().query({} as MeasurementQuery).then((all: Measurement[]) => {
      for (let i = 0; i < all.length; i++) {
        if (all[i].pointId === pointId) {
          orderService.createManual(all[i], this.me(), patrolId);
          break;
        }
      }
    }).catch(() => {});
  }

  @Builder
  patrolSection() {
    Column({ space: 8 }) {
      Row() {
        Text('巡检任务')
          .fontSize(12)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.themePal().ink)
        Blank()
        Text(`${this.patrols.filter((t: PatrolTask) => t.status === '待执行').length} 项待执行`)
          .fontSize(9)
          .fontColor(this.themePal().muted)
      }
      .width('100%')

      ForEach(this.patrols, (t: PatrolTask) => {
        Column({ space: 4 }) {
          Row({ space: 6 }) {
            Text(t.kind)
              .fontSize(8)
              .fontColor(this.themePal().blue)
              .backgroundColor(this.themePal().blueSoft)
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .borderRadius(5)
            Text(t.title)
              .fontSize(10)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.themePal().ink)
              .layoutWeight(1)
            Text(t.status)
              .fontSize(8)
              .fontColor(t.status === '已完成' ? this.themePal().mint : this.themePal().amber)
          }
          .width('100%')

          Text(t.status === '已完成'
            ? `${t.assignee} · ${t.record}`
            : `${t.assignee} · ${displayPointId(t.pointId)} · 待执行`)
            .fontSize(9)
            .fontColor(this.themePal().muted)
            .width('100%')

          if (t.status === '待执行') {
            Button('现场打卡')
              .fontSize(9)
              .height(26)
              .padding({ left: 10, right: 10 })
              .fontColor(Color.White)
              .backgroundColor(this.themePal().mint)
              .borderRadius(8)
              .alignSelf(ItemAlign.Start)
              .onClick(() => {
                this.checkinId = t.id;
                this.checkinRecord = '';
                this.checkinPhotos = 0;
                this.checkinRisk = false;
              })
          }
        }
        .width('100%')
        .padding(10)
        .backgroundColor(this.themePal().soft)
        .borderRadius(10)
        .alignItems(HorizontalAlign.Start)
      }, (t: PatrolTask) => `${t.id}_${t.status}_${t.record}`)
    }
    .width('100%')
    .margin({ left: 12, right: 12 })
    .padding(12)
    .backgroundColor(this.themePal().card)
    .borderRadius(14)
    .border({ width: 1, color: this.themePal().line })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  timeoutRuleCard() {
    Column({ space: 4 }) {
      Row() {
        Text('超时分级预警机制')
          .fontSize(11)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.themePal().ink)
        Blank()
        Text('自动执行')
          .fontSize(8)
          .fontColor(this.themePal().mint)
          .backgroundColor(this.themePal().mintSoft)
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .borderRadius(5)
      }
      .width('100%')
      Text('· 紧急工单 30 分钟未认领 → 提醒当班主管；延后 15 分钟仍无响应，自动升级推送更高层级管理人员')
        .fontSize(9)
        .fontColor(this.themePal().muted)
        .width('100%')
      Text('· 一般工单 4 小时无进展 → 推送主管提醒；超时记录写入工单流转日志，作为考核依据')
        .fontSize(9)
        .fontColor(this.themePal().muted)
        .width('100%')
    }
    .width('100%')
    .margin({ left: 12, right: 12 })
    .padding(12)
    .backgroundColor(this.themePal().soft)
    .borderRadius(14)
    .border({ width: 1, color: this.themePal().line })
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Column() {
      PhotoPageHeader({
        title: '待办工单',
        subtitle: '认领 · 协同处置 · 审核归档 · 时效管控',
        kind: 'teaching',
        badge: `${this.counts()[0] + this.counts()[1] + this.counts()[2]} 单进行中`,
        themeVersion: this.themeVersion
      })

      // 板块D 消息铃铛入口
      Row({ space: 8 }) {
        Stack({ alignContent: Alignment.TopEnd }) {
          Text('🔔')
            .fontSize(14)
          if (this.unread > 0) {
            Text(`${this.unread}`)
              .fontSize(7)
              .fontColor(Color.White)
              .backgroundColor(this.themePal().red)
              .width(13)
              .height(13)
              .borderRadius(7)
              .textAlign(TextAlign.Center)
              .margin({ top: -4, right: -6 })
          }
        }
        .width(20)
        .height(18)

        Text('消息中心')
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.themePal().ink)
        Text('新告警 · 转派 · 闭环 · 巡检 · 超时 · 升级')
          .fontSize(8)
          .fontColor(this.themePal().faint)
        Blank()
        Text('进入 ›')
          .fontSize(10)
          .fontColor(this.themePal().blue)
      }
      .width('100%')
      .margin({ left: 12, right: 12, top: 6, bottom: 4 })
      .padding(10)
      .backgroundColor(this.themePal().card)
      .borderRadius(12)
      .border({ width: 1, color: this.themePal().line })
      .onClick(() => {
        this.onOpenMessages();
      })

      this.taskLocator()

      if (this.transferId !== '') {
        this.transferPanel()
      }
      if (this.checkinId !== '') {
        this.checkinPanel()
      }

      Scroll() {
        Column({ space: 8 }) {
          if (this.filtered().length === 0) {
            Text('没有符合条件的工单，请调整筛选条件后点击“确定筛选”')
              .fontSize(10)
              .fontColor(this.themePal().faint)
              .width('100%')
              .textAlign(TextAlign.Center)
              .padding(20)
          } else {
            ForEach(this.filtered(), (o: WorkOrder) => {
              this.orderRow(o)
            }, (o: WorkOrder) => `${o.id}_${o.status}_${o.level}_${o.claimedBy}_${o.timeoutStage}_${o.interference}`)
          }

          this.patrolSection()
          this.timeoutRuleCard()

          Text('认领后全员同步显示"已被XX认领" · 同点位短时间重复告警自动合并，不重复群发通知')
            .fontSize(8)
            .fontColor(this.themePal().faint)
            .width('100%')
            .textAlign(TextAlign.Center)
            .padding({ top: 6, bottom: 18 })
        }
        .width('100%')
        .padding({ top: 8 })
      }
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .align(Alignment.Top)
    }
    .width('100%')
    .height('100%')
    .opacity(this.themeVersion >= 0 ? 1 : 1)
  }
}
