 /**
 * 监测页 —— 全局实时态势观测（文档 Tab1）
 *
 * 板块A 搜索&筛选（建筑/楼层/类型/状态/分组） / 板块B 风险看板（紧急置顶栏粘性悬浮 + 统计卡片）/
 * 板块C 建筑概览·测点列表双视图 / 板块E 刷新控制与状态高亮。
 * 本页只做查看研判与发起工单，认领、处置、闭环全部收敛至待办 Tab。
 *
 * 归属：C
 */

import {
  Measurement, MeasurementQuery, BUILDINGS, BuildingInfo, SensorType, buildingName, displayNameOf
} from '../data/IMeasurementRepo';
import { RepoFactory, USE_DEVICE, USE_CLOUD } from '../data/RepoFactory';
import { DeviceRepo } from '../data/DeviceRepo';
import { WorkOrder, orderService, typeName, levelName } from '../service/OrderService';
import { settingsService } from '../service/SettingsService';
import { promptAction } from '@kit.ArkUI';
import { http } from '@kit.NetworkKit';
import { pal, Theme, Pal } from '../common/Theme';
import { PhotoPageHeader } from '../common/PhotoPageHeader';
import {
  PointStatus, statusLabel, statusColorKey, causeTag, groupLabel, isKeyPoint,
  statusOf, agoText, RefreshPeriod
} from '../common/PointMeta';
import { safeUnit } from '../service/HistoryService';

/** 状态筛选桶：正常 / 告警 / 离线 / 临近 */
type StatusBucket = '' | 'normal' | 'urgent' | 'alarm' | 'offline' | 'near';

interface AiBody {
  summary: string;
  risk: string;
  source: string;
  actions: string[];
  latency_ms: number;
}

interface AiResp {
  code: number;
  ai: AiBody;
}

@Component
export struct MonitorView {
  @Prop themeVersion: number = 0;
  @Prop @Watch('onActiveChange') active: boolean = false;
  @StorageProp('refreshPeriod') @Watch('onPeriod') period: string = '30s';
  @State display: Measurement[] = [];
  @State orders: WorkOrder[] = [];
  @State lastUpdateTs: number = Date.now();
  @State linkVersion: number = 0;
  @StorageProp('cloudFallbackLocal') cloudFallback: boolean = false;
  @State carouselIndex: number = 0;
  @State aiSummary: string = '';   // AI 研判结论（空则不显示）
  @State aiRisk: string = '';
  @State aiActions: string[] = [];
  @State aiSource: string = '';
  @State aiLatency: number = 0;
  @Link searchText: string;
  @Link filterBuilding: string;
  @Link filterFloor: number;
  @Link filterType: string;
  @Link filterStatus: string;
  @Link group: string;
  @Link statsFilter: string;
  @Link viewMode: string;
  @Link locationDetail: boolean;
  @State buildingFilterExpanded: boolean = false;
  @State floorFilterExpanded: boolean = false;
  @State typeFilterExpanded: boolean = false;
  @State statusFilterExpanded: boolean = false;
  @State buildVer: number = 0;          // 状态高亮触发重渲染

  onOpenPoint: (id: string) => void = () => {};
  onGoTodo: () => void = () => {};

  private repoHandle: number = -1;
  private orderHandle: number = -1;
  private timerId: number = -1;
  private carouselTimerId: number = -1;
  private linkTimerId: number = -1;
  private aiTimerId: number = -1;
  private linkRepo: DeviceRepo | undefined = undefined;
  private calcRisk: Map<string, string> = new Map();
  private calcStat: Map<string, number[]> = new Map();
  private calcBucket: Map<string, StatusBucket> = new Map<string, StatusBucket>();
  private bucketCounts: Map<StatusBucket, number> = new Map<StatusBucket, number>();
  private filteredCache: Measurement[] = [];
  private filteredCacheKey: string = '';
  private filterVersion: number = 0;
  private prevStatus: Map<string, PointStatus> = new Map<string, PointStatus>();
  private changedAt: Map<string, number> = new Map<string, number>();
  private urgentPopupQueue: string[] = [];
  private urgentPopupShowing: boolean = false;

  private themePal(): Pal {
    const version: number = this.themeVersion;
    return version >= 0 ? pal() : new Pal();
  }

  aboutToAppear(): void {
    const repo = RepoFactory.get();
    if (repo instanceof DeviceRepo) {
      this.linkRepo = repo;
    }
    this.repoHandle = repo.subscribe({} as MeasurementQuery, (list: Measurement[]) => {
      if (!this.active) {
        this.syncPreviousStatuses(list);
        return;
      }
      if (this.period !== 'off') {
        this.display = list;
        this.lastUpdateTs = Date.now();
      }
      this.trackChanges(list);
      this.recalc();
    });
    this.orderHandle = orderService.subscribe((list: WorkOrder[]) => {
      if (!this.active) {
        return;
      }
      this.orders = list;
      this.recalc();
    });
    this.startTimers();
  }

  private onActiveChange(): void {
    if (this.active) {
      this.orders = orderService.all();
      RepoFactory.get().query({} as MeasurementQuery).then((list: Measurement[]) => {
        if (!this.active) {
          return;
        }
        this.display = list;
        this.lastUpdateTs = Date.now();
        this.syncPreviousStatuses(list);
        this.recalc();
      });
      this.startTimers();
    } else {
      this.stopTimers();
    }
  }

  private syncPreviousStatuses(list: Measurement[]): void {
    for (let i = 0; i < list.length; i++) {
      this.prevStatus.set(list[i].pointId, statusOf(list[i], settingsService.thresholdsFor(list[i].type)));
    }
  }

  aboutToDisappear(): void {
    RepoFactory.get().unsubscribe(this.repoHandle);
    orderService.unsubscribe(this.orderHandle);
    this.stopTimers();
  }

  private stopTimers(): void {
    if (this.timerId !== -1) {
      clearInterval(this.timerId);
      this.timerId = -1;
    }
    if (this.carouselTimerId !== -1) {
      clearInterval(this.carouselTimerId);
      this.carouselTimerId = -1;
    }
    if (this.linkTimerId !== -1) {
      clearInterval(this.linkTimerId);
      this.linkTimerId = -1;
    }
  }

  /** 拉取 AI 研判；失败静默保留上一次内容，不影响主流程 */
  private fetchAi(): void {
    const req: http.HttpRequest = http.createHttp();
    req.request('http://10.0.2.2:8081/api/ai', {
      method: http.RequestMethod.GET,
      connectTimeout: 4000,
      readTimeout: 8000
    }).then((resp: http.HttpResponse) => {
      if (resp.responseCode !== 200) {
        return;
      }
      const obj: AiResp = JSON.parse(resp.result as string) as AiResp;
      const ai: AiBody = obj.ai;
      if (ai !== undefined && ai !== null && ai.summary !== undefined &&
        ai.summary !== null && ai.summary.length > 0) {
        this.aiSummary = ai.summary;
        this.aiRisk = ai.risk === undefined || ai.risk === null ? '' : ai.risk;
        this.aiActions = ai.actions === undefined || ai.actions === null ? [] : ai.actions;
        this.aiSource = ai.source === undefined || ai.source === null ? '' : ai.source;
        this.aiLatency = ai.latency_ms === undefined || ai.latency_ms === null ? 0 : ai.latency_ms;
      }
    }).catch(() => {
      // 网络/服务异常：保持现状，不打扰用户
    }).finally(() => {
      req.destroy();
    });
  }

  private startTimers(): void {
    this.setupTimer();
    if (USE_CLOUD) {
      if (this.aiTimerId !== -1) {
        clearInterval(this.aiTimerId);
      }
      this.fetchAi();
      this.aiTimerId = setInterval(() => {
        if (this.active) {
          this.fetchAi();
        }
      }, 15000);
    }
    if (this.carouselTimerId !== -1) {
      clearInterval(this.carouselTimerId);
    }
    this.carouselTimerId = setInterval(() => {
      if (this.active && this.display.length > 0) {
        this.carouselIndex = (this.carouselIndex + 1) % this.display.length;
      }
    }, 5000);
    if (USE_DEVICE) {
      if (this.linkTimerId !== -1) {
        clearInterval(this.linkTimerId);
      }
      this.linkTimerId = setInterval(() => {
        if (this.active) {
          this.linkVersion++;
        }
      }, 800);
    }
  }

  private onPeriod(): void {
    if (this.active) {
      this.setupTimer();
    }
    if (this.active && this.period !== 'off') {
      RepoFactory.get().query({} as MeasurementQuery).then((list: Measurement[]) => {
        this.display = list;
        this.lastUpdateTs = Date.now();
        this.recalc();
      });
    }
  }

  private setupTimer(): void {
    if (this.timerId !== -1) {
      clearInterval(this.timerId);
      this.timerId = -1;
    }
    const ms: number = this.period === '30s' ? 30000 : (this.period === '1min' ? 60000 : (this.period === '5min' ? 300000 : 0));
    if (ms > 0) {
      this.timerId = setInterval(() => {
        this.lastUpdateTs = Date.now();
        this.buildVer++;
      }, ms);
    }
  }

  /** 状态变更高亮：记录变化时间，5 秒内条目柔和高亮 */
  private trackChanges(list: Measurement[]): void {
    let hit: boolean = false;
    const now: number = Date.now();
    const newUrgent: string[] = [];
    for (let i = 0; i < list.length; i++) {
      const m: Measurement = list[i];
      const s: PointStatus = statusOf(m, settingsService.thresholdsFor(m.type));
      const prev: PointStatus | undefined = this.prevStatus.get(m.pointId);
      if (prev !== undefined && prev !== s) {
        this.changedAt.set(m.pointId, now);
        hit = true;
      }
      if (s === 'urgent' && prev !== 'urgent' && settingsService.emergencyPopup &&
        m.value !== null) {
        newUrgent.push(`${this.localizedPointName(m.pointId, m.type, m.source)}：${m.value} ${m.unit}`);
      }
      this.prevStatus.set(m.pointId, s);
    }
    if (hit) {
      this.buildVer++;
    }
    if (newUrgent.length > 0) {
      this.urgentPopupQueue.push(newUrgent.join('\n'));
      this.showNextUrgentPopup();
    }
  }

  private showNextUrgentPopup(): void {
    if (this.urgentPopupShowing || this.urgentPopupQueue.length === 0) {
      return;
    }
    const message: string = this.urgentPopupQueue.shift() ?? '';
    this.urgentPopupShowing = true;
    promptAction.showDialog({
      title: '紧急预警',
      message: message,
      backgroundColor: '#D93025',
      backgroundBlurStyle: BlurStyle.NONE,
      buttons: [{ text: '知道了', color: '#FFFFFF' }]
    }).then(() => {
      this.urgentPopupShowing = false;
      this.showNextUrgentPopup();
    }).catch(() => {
      this.urgentPopupShowing = false;
      promptAction.showToast({ message: '紧急预警弹窗显示失败' });
      this.showNextUrgentPopup();
    });
  }

  private recentlyChanged(pointId: string): boolean {
    const t: number | undefined = this.changedAt.get(pointId);
    return t !== undefined && (Date.now() - t) < 5000;
  }

  // ---------------- 过滤与统计 ----------------

  private matchText(m: Measurement): boolean {
    const q: string = this.searchText.trim();
    if (q.length === 0) {
      return true;
    }
    const pos: string = `${buildingName(m.buildingId)}${m.floor}F${typeName(m.type)}`;
    return m.pointId.indexOf(q) >= 0 || buildingName(m.buildingId).indexOf(q) >= 0 || pos.indexOf(q) >= 0;
  }

  private bucketOf(m: Measurement): StatusBucket {
    if (this.calcBucket.has(m.pointId)) {
      const cached: StatusBucket | undefined = this.calcBucket.get(m.pointId);
      return cached === undefined ? 'normal' : cached;
    }
    const s: PointStatus = statusOf(m, settingsService.thresholdsFor(m.type));
    // 离线优先：设备失联时读数不可信，不再按工单 / 读数判告警
    if (s === 'offline_comm' || s === 'offline_power') {
      return 'offline';
    }
    // 告警是"事件"：其次按未闭环工单归类，与置顶栏 / 建筑卡同口径，避免同点重复计数
    if (orderService.hasUrgentOpen(m.pointId)) {
      return 'urgent';
    }
    if (orderService.hasNonUrgentOpen(m.pointId)) {
      return 'alarm';
    }
    if (s === 'urgent') {
      return 'urgent';
    }
    if (s === 'alarm' || s === 'near') {
      return 'alarm';
    }
    return 'normal';
  }

  private filtered(): Measurement[] {
    const key: string = `${this.filterVersion}|${this.searchText}|${this.filterBuilding}|${this.filterFloor}|` +
      `${this.filterType}|${this.filterStatus}|${this.group}|${this.statsFilter}`;
    if (key === this.filteredCacheKey) {
      return this.filteredCache;
    }
    const out: Measurement[] = [];
    for (let i = 0; i < this.display.length; i++) {
      const m: Measurement = this.display[i];
      if (!this.matchText(m)) {
        continue;
      }
      if (this.filterBuilding !== '' && m.buildingId !== this.filterBuilding) {
        continue;
      }
      if (this.filterFloor !== 0 && m.floor !== this.filterFloor) {
        continue;
      }
      if (this.filterType !== '' && m.type !== this.filterType) {
        continue;
      }
      if (this.filterStatus !== '' && this.bucketOf(m) !== this.filterStatus) {
        continue;
      }
      if (this.group !== 'all') {
        const key: boolean = isKeyPoint(m.pointId);
        if (this.group === 'key' && !key) {
          continue;
        }
        if (this.group === 'normal' && key) {
          continue;
        }
      }
      if (this.statsFilter !== '' && this.bucketOf(m) !== this.statsFilter) {
        continue;
      }
      out.push(m);
    }
    const devicePoints: Measurement[] = [];
    const mockPoints: Measurement[] = [];
    for (let i = 0; i < out.length; i++) {
      if (out[i].source === 'device') {
        devicePoints.push(out[i]);
      } else {
        mockPoints.push(out[i]);
      }
    }
    const deviceOrder: string[] = [
      'JX-A-F01-W01', 'JX-A-F01-W02', 'JX-A-F01-W03', 'JX-A-F01-S01', 'JX-A-F01-T01'
    ];
    devicePoints.sort((a: Measurement, b: Measurement) => {
      const aRank: number = deviceOrder.indexOf(a.pointId);
      const bRank: number = deviceOrder.indexOf(b.pointId);
      const aOrder: number = aRank < 0 ? deviceOrder.length : aRank;
      const bOrder: number = bRank < 0 ? deviceOrder.length : bRank;
      if (aOrder !== bOrder) {
        return aOrder - bOrder;
      }
      return a.pointId.localeCompare(b.pointId);
    });
    this.filteredCache = devicePoints.concat(mockPoints);
    this.filteredCacheKey = key;
    return this.filteredCache;
  }

  private deviceTiltB(): Measurement | undefined {
    for (let i = 0; i < this.display.length; i++) {
      const m: Measurement = this.display[i];
      if (m.source === 'device' && m.pointId === 'JX-A-F01-W03') {
        return m;
      }
    }
    return undefined;
  }

  private deviceTiltBLabel(): string {
    const measurement: Measurement | undefined = this.deviceTiltB();
    if (measurement === undefined) {
      return '倾角B —— 未接入';
    }
    return `倾角B ${measurement.value === null ? '--' : measurement.value} ${measurement.unit}`;
  }

  private countBucket(b: StatusBucket): number {
    const count: number | undefined = this.bucketCounts.get(b);
    return count === undefined ? 0 : count;
  }

  private urgentCount(): number {
    return orderService.urgentOpenCount();
  }

  private buildingRisk(bid: string): string {
    const v: string | undefined = this.calcRisk.get(bid);
    return v === undefined ? 'mint' : v;
  }

  private buildingStat(bid: string): number[] {
    const v: number[] | undefined = this.calcStat.get(bid);
    return v === undefined ? [0, 0] : v;
  }

  /** 每次渲染只算一遍建筑风险/统计（原先 key+卡片反复全量扫描，O(卡数×数据量)） */
  private recalc(): void {
    this.calcRisk.clear();
    this.calcStat.clear();
    this.calcBucket.clear();
    this.bucketCounts.clear();
    this.filterVersion++;
    const buckets: StatusBucket[] = ['normal', 'urgent', 'alarm', 'offline', 'near'];
    for (let i = 0; i < buckets.length; i++) {
      this.bucketCounts.set(buckets[i], 0);
    }
    const activeLevel: Map<string, number> = new Map<string, number>();
    const buildingLevel: Map<string, number> = new Map<string, number>();
    const buildingStats: Map<string, number[]> = new Map<string, number[]>();
    for (let k = 0; k < BUILDINGS.length; k++) {
      const bid: string = BUILDINGS[k].id;
      buildingLevel.set(bid, 0);
      buildingStats.set(bid, [0, 0]);
    }
    for (let i = 0; i < this.orders.length; i++) {
      const o: WorkOrder = this.orders[i];
      if (o.status !== 'unclaimed' && o.status !== 'processing' && o.status !== 'review') {
        continue;
      }
      const currentLevel: number | undefined = activeLevel.get(o.pointId);
      if (currentLevel === undefined || o.level > currentLevel) {
        activeLevel.set(o.pointId, o.level);
      }
      const maxLevel: number | undefined = buildingLevel.get(o.buildingId);
      if (maxLevel !== undefined && o.level > maxLevel) {
        buildingLevel.set(o.buildingId, o.level);
      }
      if (o.level >= 3) {
        const stats: number[] | undefined = buildingStats.get(o.buildingId);
        if (stats !== undefined) {
          stats[0]++;
        }
      }
    }
    for (let i = 0; i < this.display.length; i++) {
      const m: Measurement = this.display[i];
      const status: PointStatus = statusOf(m, settingsService.thresholdsFor(m.type));
      let bucket: StatusBucket = 'normal';
      if (status === 'offline_comm' || status === 'offline_power') {
        bucket = 'offline';
        const stats: number[] | undefined = buildingStats.get(m.buildingId);
        if (stats !== undefined) {
          stats[1]++;
        }
      } else {
        const orderLevel: number | undefined = activeLevel.get(m.pointId);
        if (orderLevel !== undefined) {
          bucket = orderLevel >= 3 ? 'urgent' : 'alarm';
        } else if (status === 'urgent') {
          bucket = 'urgent';
        } else if (status === 'alarm' || status === 'near') {
          bucket = 'alarm';
        }
      }
      this.calcBucket.set(m.pointId, bucket);
      const count: number | undefined = this.bucketCounts.get(bucket);
      this.bucketCounts.set(bucket, count === undefined ? 1 : count + 1);
    }
    for (let k = 0; k < BUILDINGS.length; k++) {
      const bid: string = BUILDINGS[k].id;
      const maxLevel: number | undefined = buildingLevel.get(bid);
      const maxLv: number = maxLevel === undefined ? 0 : maxLevel;
      this.calcRisk.set(bid, maxLv >= 3 ? 'red' : (maxLv === 2 ? 'orange' : (maxLv === 1 ? 'amber' : 'mint')));
      const stats: number[] | undefined = buildingStats.get(bid);
      this.calcStat.set(bid, stats === undefined ? [0, 0] : stats);
    }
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
    if (key === 'faint') {
      return p.faint;
    }
    return p.muted;
  }

  private softOf(key: string): string {
    const p = this.themePal();
    if (key === 'red') {
      return p.redSoft;
    }
    if (key === 'orange') {
      return p.orangeSoft;
    }
    if (key === 'amber') {
      return p.amberSoft;
    }
    if (key === 'mint') {
      return p.mintSoft;
    }
    if (key === 'blue') {
      return p.blueSoft;
    }
    return p.soft;
  }

  // ---------------- 板块A 搜索与筛选 ----------------

  @Builder
  filterChip(label: string, key: string) {
    Text(label)
      .fontSize(10)
      .fontColor(this.group === key ? this.themePal().blue : this.themePal().muted)
      .backgroundColor(this.group === key ? this.themePal().blueSoft : this.themePal().card)
      .padding({ left: 10, right: 10, top: 5, bottom: 5 })
      .borderRadius(14)
      .border({ width: 1, color: this.group === key ? this.themePal().blue : this.themePal().line })
      .onClick(() => {
        this.group = key;
      })
  }

  @Builder
  dropChip(label: string, key: string) {
    Row({ space: 4 }) {
      Text(label)
        .fontSize(9)
        .fontColor(this.themePal().muted)
      Text(this.curOption(key))
        .fontSize(10)
        .fontColor(this.themePal().ink)
        .layoutWeight(1)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      Text(this.filterExpanded(key) ? '▴' : '▾')
        .fontSize(8)
        .fontColor(this.themePal().faint)
    }
    .width('48%')
    .padding({ left: 10, right: 10, top: 6, bottom: 6 })
    .backgroundColor(this.themePal().card)
    .borderRadius(14)
  .border({ width: 1, color: this.filterExpanded(key) ? this.themePal().blue : this.themePal().line })
  .onClick(() => {
    this.toggleFilter(key);
  })
  }

  private filterExpanded(key: string): boolean {
  if (key === 'building') {
    return this.buildingFilterExpanded;
  }
  if (key === 'floor') {
    return this.floorFilterExpanded;
  }
  if (key === 'type') {
    return this.typeFilterExpanded;
  }
  return this.statusFilterExpanded;
  }

  private toggleFilter(key: string): void {
  if (key === 'building') {
    this.buildingFilterExpanded = !this.buildingFilterExpanded;
  } else if (key === 'floor') {
    this.floorFilterExpanded = !this.floorFilterExpanded;
  } else if (key === 'type') {
    this.typeFilterExpanded = !this.typeFilterExpanded;
  } else {
    this.statusFilterExpanded = !this.statusFilterExpanded;
  }
  }

  private applyBuildingOption(value: string): void {
  this.filterBuilding = value === '全部建筑' ? '' : this.findBuildingId(value);
  this.buildingFilterExpanded = false;
  }

  private findBuildingId(name: string): string {
  for (let i = 0; i < BUILDINGS.length; i++) {
    if (BUILDINGS[i].name === name) {
      return BUILDINGS[i].id;
    }
  }
  return '';
  }

  private applyFloorOption(value: string): void {
  this.filterFloor = value === '全部楼层' ? 0 : Number(value.substring(0, 1));
  this.floorFilterExpanded = false;
  }

  private applyTypeOption(value: string): void {
  this.filterType = value === '全部类型' ? '' : (value === '倾角' ? 'tilt' :
    (value === '裂缝' ? 'crack' : (value === '加速度' ? 'vibration' : 'temp')));
  this.typeFilterExpanded = false;
  }

  private applyStatusOption(value: string): void {
  this.filterStatus = value === '全部状态' ? '' :
    (value === '正常' ? 'normal' : (value === '告警' ? 'alarm' : 'offline'));
  this.statusFilterExpanded = false;
  }

  @Builder
  buildingOptionWrap() {
  if (this.buildingFilterExpanded) {
    Scroll() {
      Row({ space: 6 }) {
        ForEach(['全部建筑', 'A 座教学楼', 'B 座教学楼', '1 号寝室楼', '2 号寝室楼', '第一餐厅', '图书馆'], (option: string) => {
          Text(option)
            .fontSize(10)
            .fontColor(this.buildingLabel() === option ? Color.White : this.themePal().ink3)
            .backgroundColor(this.buildingLabel() === option ? this.themePal().blue : this.themePal().soft)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .borderRadius(12)
            .onClick(() => this.applyBuildingOption(option))
        }, (option: string) => `building_${option}_${this.buildingLabel() === option}`)
      }
    }
    .width('100%')
    .height(32)
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
  }
  }

  @Builder
  floorOptionWrap() {
  if (this.floorFilterExpanded) {
    Row({ space: 6 }) {
      ForEach(['全部楼层', '1F', '2F', '3F', '4F', '5F', '6F'], (option: string) => {
        Text(option)
          .fontSize(10)
          .fontColor(this.floorLabel() === option ? Color.White : this.themePal().ink3)
          .backgroundColor(this.floorLabel() === option ? this.themePal().blue : this.themePal().soft)
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .borderRadius(12)
          .onClick(() => this.applyFloorOption(option))
      }, (option: string) => `floor_${option}_${this.floorLabel() === option}`)
    }
    .width('100%')
    .height(32)
    .justifyContent(FlexAlign.Start)
  }
  }

  @Builder
  typeOptionWrap() {
  if (this.typeFilterExpanded) {
    Row({ space: 6 }) {
      ForEach(['全部类型', '倾角', '裂缝', '加速度', '温湿度'], (option: string) => {
        Text(option)
          .fontSize(10)
          .fontColor(this.typeLabel() === option ? Color.White : this.themePal().ink3)
          .backgroundColor(this.typeLabel() === option ? this.themePal().blue : this.themePal().soft)
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .borderRadius(12)
          .onClick(() => this.applyTypeOption(option))
      }, (option: string) => `type_${option}_${this.typeLabel() === option}`)
    }
    .width('100%')
    .height(32)
    .justifyContent(FlexAlign.Start)
  }
  }

  @Builder
  statusOptionWrap() {
  if (this.statusFilterExpanded) {
    Row({ space: 6 }) {
      ForEach(['全部状态', '正常', '告警', '离线'], (option: string) => {
        Text(option)
          .fontSize(10)
          .fontColor(this.statusLabel2() === option ? Color.White : this.themePal().ink3)
          .backgroundColor(this.statusLabel2() === option ? this.themePal().blue : this.themePal().soft)
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .borderRadius(12)
          .onClick(() => this.applyStatusOption(option))
      }, (option: string) => `status_${option}_${this.statusLabel2() === option}`)
    }
    .width('100%')
    .height(32)
    .justifyContent(FlexAlign.Start)
  }
  }

  private curOption(key: string): string {
  if (key === 'building') {
    return this.buildingLabel();
  }
  if (key === 'floor') {
    return this.floorLabel();
  }
  if (key === 'type') {
    return this.typeLabel();
  }
  return this.statusLabel2();
  }

  private buildingLabel(): string {
    if (this.filterBuilding === '') {
      return '全部建筑';
    }
    return buildingName(this.filterBuilding);
  }

  private floorLabel(): string {
    return this.filterFloor === 0 ? '全部楼层' : `${this.filterFloor}F`;
  }

  private typeLabel(): string {
    if (this.filterType === '') {
      return '全部类型';
    }
    if (this.filterType === 'temp') {
      return '温湿度';
    }
    return typeName(this.filterType as 'tilt' | 'crack' | 'vibration');
  }

  private statusLabel2(): string {
    if (this.filterStatus === '') {
      return '全部状态';
    }
    if (this.filterStatus === 'normal') {
      return '正常';
    }
    if (this.filterStatus === 'alarm') {
      return '告警';
    }
    if (this.filterStatus === 'offline') {
      return '离线';
    }
    return '临近';
  }

  @Builder
  searchArea() {
    Column({ space: 8 }) {
      TextInput({ placeholder: '搜索建筑名称 / 测点编号 / 安装位置', text: this.searchText })
        .fontSize(12)
        .fontColor(this.themePal().ink)
        .placeholderColor(this.themePal().muted)
        .height(38)
        .backgroundColor(this.themePal().card)
        .borderRadius(10)
        .onChange((v: string) => {
          this.searchText = v;
        })

      Row({ space: 8 }) {
        this.dropChip('建筑', 'building')
        this.dropChip('楼层', 'floor')
      }
      .width('100%')

      Row({ space: 8 }) {
        this.dropChip('类型', 'type')
        this.dropChip('状态', 'status')
      }
      .width('100%')

      Column({ space: 6 }) {
        this.buildingOptionWrap()
        this.floorOptionWrap()
        this.typeOptionWrap()
        this.statusOptionWrap()
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)

      Row({ space: 6 }) {
        this.filterChip('全部测点', 'all')
        this.filterChip('重点结构组', 'key')
        this.filterChip('普通测点组', 'normal')
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 10, bottom: 8 })
  }
  // ---------------- 板块B-1 紧急告警置顶栏（粘性悬浮） ----------------

  private urgentOpenList(): WorkOrder[] {
    return orderService.urgentOpenOrders();
  }

  @Builder
  urgentBanner() {
    Column({ space: 10 }) {
      Row() {
        Text('紧急告警置顶')
          .fontSize(12)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.themePal().red)
        Blank()
        Text('仅未闭环紧急 · 超时最久优先')
          .fontSize(8)
          .fontColor(this.themePal().muted)
      }
      .width('100%')

      if (this.urgentCount() === 0) {
        Row({ space: 6 }) {
          Text('✓')
            .fontSize(12)
            .fontColor(Color.White)
            .width(18)
            .height(18)
            .borderRadius(9)
            .backgroundColor(this.themePal().mint)
            .textAlign(TextAlign.Center)
          Text('当前无未闭环紧急告警')
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.themePal().mint)
        }
        .width('100%')
        .padding(12)
        .backgroundColor(this.themePal().mintSoft)
        .borderRadius(12)
        .border({ width: 1, color: this.themePal().mint })
      } else {
        List({ space: 8 }) {
          ForEach(this.urgentOpenList(), (o: WorkOrder) => {
            ListItem() {
              Column({ space: 6 }) {
                Row() {
                  Text(levelName(o.level))
                    .fontSize(8)
                    .fontColor(Color.White)
                    .backgroundColor(this.themePal().red)
                    .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                    .borderRadius(5)
                  Text(this.localizedPointName(o.pointId, o.type, o.source))
                    .fontSize(12)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.themePal().ink)
                  Blank()
                  Text(`超时${Math.floor((Date.now() - o.firstTs) / 60000)}分钟`)
                    .fontSize(8)
                    .fontColor(this.themePal().red)
                }
                .width('100%')

                Text(`${buildingName(o.buildingId)} · ${o.floor}F · ${typeName(o.type)} ${o.value}${safeUnit(o.type)}`)
                  .fontSize(10)
                  .fontColor(this.themePal().ink3)
                  .width('100%')

                Text(`告警发生 ${agoText(o.firstTs)} · 状态：${o.status === 'unclaimed' ? '未认领' : (o.status === 'processing' ? `已由${o.claimedBy}处理中` : '待审核')}`)
                  .fontSize(9)
                  .fontColor(this.themePal().muted)
                  .width('100%')

                Row({ space: 8 }) {
                  Button('查看测点')
                    .fontSize(9)
                    .height(26)
                    .padding({ left: 10, right: 10 })
                    .fontColor(Theme.isDark() ? Color.White : this.themePal().red)
                    .backgroundColor(this.themePal().redSoft)
                    .borderRadius(8)
                    .onClick(() => {
                      this.onOpenPoint(o.pointId);
                    })
                  Button('创建待办工单')
                    .fontSize(9)
                    .height(26)
                    .padding({ left: 10, right: 10 })
                    .fontColor(Color.White)
                    .backgroundColor(this.themePal().red)
                    .borderRadius(8)
                    .onClick(() => {
                      this.onGoTodo();
                    })
                }
                .width('100%')
              }
              .width(240)
              .padding(10)
              .alignItems(HorizontalAlign.Start)
              .backgroundColor(this.themePal().redSoft)
              .borderRadius(12)
              .border({ width: 1, color: this.themePal().red })
            }
          }, (o: WorkOrder) => `urg_${o.id}_${o.level}_${o.status}_${o.mergeCount}`)
        }
        .width('100%')
        .height(120)
        .listDirection(Axis.Horizontal)
        .scrollBar(BarState.Off)
      }
    }
    .width('100%')
    .margin({ left: 12, right: 12, top: 4, bottom: 14 })
    .padding({ left: 12, right: 12, top: 12, bottom: 4 })
    .backgroundColor(this.themePal().card)
    .borderRadius(14)
    .border({ width: 0, color: Color.Transparent })
  }

  // ---------------- 板块B-2 全局统计卡片 ----------------

  @Builder
  statCard(label: string, value: number, colorKey: string, filterKey: string) {
    Column({ space: 3 }) {
      Text(`${value}`)
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.statsFilter === filterKey ? this.colorOf(colorKey) : this.themePal().ink)
      Text(label)
        .fontSize(9)
        .fontColor(this.statsFilter === filterKey ? this.colorOf(colorKey) : this.themePal().muted)
    }
    .layoutWeight(1)
    .height(64)
    .justifyContent(FlexAlign.Center)
    .backgroundColor(this.statsFilter === filterKey ? this.softOf(colorKey) : this.themePal().card)
    .borderRadius(12)
    .border({
      width: 1,
      color: this.statsFilter === filterKey ? this.colorOf(colorKey) : this.themePal().line
    })
    .onClick(() => {
      // 点击卡片，下方视图自动过滤对应测点；再点取消
      this.statsFilter = this.statsFilter === filterKey ? '' : filterKey;
      this.viewMode = 'list';
    })
  }

  @Builder
  statsRow() {
    Row({ space: 8 }) {
      this.statCard('紧急告警', this.countBucket('urgent'), 'red', 'urgent')
      this.statCard('一般告警', this.countBucket('alarm'), 'orange', 'alarm')
      this.statCard('离线设备', this.countBucket('offline'), 'faint', 'offline')
      this.statCard('正常测点', this.countBucket('normal'), 'mint', 'normal')
    }
    .width('100%')
    .padding({ left: 12, right: 12 })
    .margin({ bottom: 14 })
  }

  // ---------------- 板块C 主体视图 ----------------

  @Builder
  viewToggle() {
    Row({ space: 6 }) {
      Text('建筑概览')
        .fontSize(10)
        .fontColor(this.viewMode === 'building' ? Color.White : this.themePal().muted)
        .backgroundColor(this.viewMode === 'building' ? this.themePal().mint : this.themePal().card)
        .padding({ left: 12, right: 12, top: 5, bottom: 5 })
        .borderRadius(14)
        .border({ width: 1, color: this.viewMode === 'building' ? this.themePal().mint : this.themePal().line })
        .onClick(() => {
          this.viewMode = 'building';
        })
      Text('测点列表')
        .fontSize(10)
        .fontColor(this.viewMode === 'list' ? Color.White : this.themePal().muted)
        .backgroundColor(this.viewMode === 'list' ? this.themePal().mint : this.themePal().card)
        .padding({ left: 12, right: 12, top: 5, bottom: 5 })
        .borderRadius(14)
        .border({ width: 1, color: this.viewMode === 'list' ? this.themePal().mint : this.themePal().line })
        .onClick(() => {
          this.viewMode = 'list';
        })
      Blank()
      if (this.statsFilter !== '' || this.filterBuilding !== '') {
        Text('清除筛选 ✕')
          .fontSize(9)
          .fontColor(this.themePal().blue)
          .onClick(() => {
            this.statsFilter = '';
            this.filterBuilding = '';
          })
      }
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 6, bottom: 6 })
  }

  @Builder
  buildingCard(b: BuildingInfo) {
    Column({ space: 6 }) {
      Row({ space: 6 }) {
        Column()
          .width(4)
          .height(30)
          .borderRadius(2)
          .backgroundColor(this.colorOf(this.buildingRisk(b.id)))
        Column({ space: 2 }) {
          Text(b.name)
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.themePal().ink)
          Text(`${b.category} · ${b.floors} 层 · ${b.area}`)
            .fontSize(9)
            .fontColor(this.themePal().muted)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')

      Row({ space: 10 }) {
        Text(`紧急 ${this.buildingStat(b.id)[0]}`)
          .fontSize(9)
          .fontColor(this.buildingStat(b.id)[0] > 0 ? this.themePal().red : this.themePal().faint)
        Text(`离线 ${this.buildingStat(b.id)[1]}`)
          .fontSize(9)
          .fontColor(this.buildingStat(b.id)[1] > 0 ? this.themePal().muted : this.themePal().faint)
        Blank()
        Text('进入测点 ›')
          .fontSize(9)
          .fontColor(this.themePal().blue)
      }
      .width('100%')
    }
    .width('100%')
    .padding(12)
    .backgroundColor(this.themePal().card)
    .borderRadius(14)
    .border({ width: 1, color: this.themePal().line })
    .onClick(() => {
      // 点击卡片进入该建筑下属测点列表
      this.filterBuilding = b.id;
      this.viewMode = 'list';
    })
  }

  private statusOfM(m: Measurement): PointStatus {
    return statusOf(m, settingsService.thresholdsFor(m.type));
  }

  private pointTitle(m: Measurement): string {
    if (m.source === 'device' && m.pointId === 'JX-A-F01-W01') {
      return `${this.localizedPointId(m.pointId)}（倾角A）`;
    }
    if (m.source === 'device' && m.pointId === 'JX-A-F01-W03') {
      return `${this.localizedPointId(m.pointId)}（倾角B）`;
    }
    if (m.type === 'tilt') {
      return `${this.localizedPointId(m.pointId)}（倾角）`;
    }
    if (m.type === 'crack') {
      return `${this.localizedPointId(m.pointId)}（裂缝）`;
    }
    if (m.type === 'temp') {
      return `${this.localizedPointId(m.pointId)}（温湿度）`;
    }
    return `${this.localizedPointId(m.pointId)}（振动）`;
  }

  private localizedPointId(pointId: string): string {
    if (pointId.indexOf('JX') === 0) {
      return `教学楼${pointId.substring(2)}`;
    }
    if (pointId.indexOf('SS') === 0) {
      return `寝室楼${pointId.substring(2)}`;
    }
    if (pointId.indexOf('CT') === 0) {
      return `食堂${pointId.substring(2)}`;
    }
    if (pointId.indexOf('TSG') === 0) {
      return `图书馆${pointId.substring(3)}`;
    }
    return pointId;
  }

  private localizedPointName(pointId: string, type: SensorType, source?: string): string {
    const name: string = displayNameOf(pointId, type, source);
    if (name.indexOf(pointId) === 0) {
      return `${this.localizedPointId(pointId)}${name.substring(pointId.length)}`;
    }
    return name;
  }

  private carouselPoint(): Measurement | undefined {
    if (this.display.length === 0) {
      return undefined;
    }
    const index: number = this.carouselIndex % this.display.length;
    return this.display[index];
  }

  private carouselTitle(): string {
    const m: Measurement | undefined = this.carouselPoint();
    return m === undefined ? '' : this.pointTitle(m);
  }

  private carouselStatus(): string {
    const m: Measurement | undefined = this.carouselPoint();
    return m === undefined ? '' : statusLabel(this.statusOfM(m), m.type);
  }

  private carouselColor(): string {
    const m: Measurement | undefined = this.carouselPoint();
    return m === undefined ? this.themePal().muted : this.colorOf(statusColorKey(this.statusOfM(m), m.type));
  }

  private carouselBadgeColor(): string {
    const m: Measurement | undefined = this.carouselPoint();
    if (m === undefined) {
      return this.themePal().muted;
    }
    const status: PointStatus = this.statusOfM(m);
    if (status === 'offline_comm' || status === 'offline_power') {
      return '#555555';
    }
    return this.colorOf(statusColorKey(status, m.type));
  }

  private carouselValue(): string {
    const m: Measurement | undefined = this.carouselPoint();
    if (m === undefined || m.value === null) {
      return '--';
    }
    return `${m.value} ${safeUnit(m.type)}`;
  }

  private carouselLocation(): string {
    const m: Measurement | undefined = this.carouselPoint();
    return m === undefined ? '' : `${buildingName(m.buildingId)} · ${m.floor}F · ${typeName(m.type)}`;
  }

  private carouselCounter(): string {
    if (this.display.length === 0) {
      return '0 / 0';
    }
    return `${(this.carouselIndex % this.display.length) + 1} / ${this.display.length}`;
  }

  private carouselThreshold(): string {
    const m: Measurement | undefined = this.carouselPoint();
    return m === undefined ? '' : this.thLabel(m);
  }

  private carouselSource(): string {
    const m: Measurement | undefined = this.carouselPoint();
    return m === undefined ? '' : (m.source === 'device' ? '测试板实时数据' : '等待测试板数据');
  }

  private carouselOnline(): string {
    const m: Measurement | undefined = this.carouselPoint();
    return m === undefined ? '' : (m.online ? '在线' : '离线');
  }

  private carouselUpdated(): string {
    const m: Measurement | undefined = this.carouselPoint();
    return m === undefined ? '' : agoText(m.ts);
  }

  private carouselPower(): string {
    const m: Measurement | undefined = this.carouselPoint();
    if (m === undefined) {
      return '';
    }
    return m.source === 'device' ? '外接供电' : `电量 ${Math.round(m.battery)}%`;
  }

  private carouselHumidity(): string {
    const m: Measurement | undefined = this.carouselPoint();
    return m === undefined || m.humidity === undefined ? '' : `湿度 ${m.humidity} %RH`;
  }

  @Builder
  nodeCarousel() {
    if (this.display.length > 0) {
      Row({ space: 12 }) {
        Column() {}
          .width(5)
          .height(112)
          .borderRadius(3)
          .backgroundColor(this.carouselColor())

        Column({ space: 8 }) {
          Row() {
            Text('节点实时数据')
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.themePal().ink)
            Blank()
            Text(this.carouselCounter())
              .fontSize(10)
              .fontColor(this.themePal().muted)
          }
          .width('100%')

          Row() {
            Text(this.carouselTitle())
              .fontSize(13)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.themePal().ink)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Blank()
            Text(this.carouselStatus())
              .fontSize(9)
              .fontColor(Color.White)
              .backgroundColor(this.carouselBadgeColor())
              .padding({ left: 8, right: 8, top: 3, bottom: 3 })
              .borderRadius(6)
          }
          .width('100%')

          Row() {
            Text(this.carouselValue())
              .fontSize(20)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.carouselColor())
            Blank()
            Text(`${this.carouselOnline()} · ${this.carouselPower()}`)
              .fontSize(10)
              .fontColor(this.themePal().muted)
          }
          .width('100%')

          Text(`位置：${this.carouselLocation()}`)
            .fontSize(11)
            .fontColor(this.themePal().muted)
            .width('100%')

          Row() {
            Text(`阈值：${this.carouselThreshold()}`)
              .fontSize(10)
              .fontColor(this.themePal().muted)
              .layoutWeight(1)
            Text(`更新：${this.carouselUpdated()}`)
              .fontSize(10)
              .fontColor(this.themePal().muted)
          }
          .width('100%')

          if (this.aiSummary.length > 0) {
            Row({ space: 4 }) {
              Text('AI')
                .fontSize(8)
                .fontColor(Color.White)
                .backgroundColor(this.themePal().blue)
                .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                .borderRadius(3)
              Text(this.aiSummary)
                .fontSize(10)
                .fontColor(this.themePal().muted)
                .maxLines(2)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
            }
            .width('100%')
            .padding({ top: 3 })
            .onClick(() => {
              let msg: string = this.aiSummary;
              if (this.aiActions.length > 0) {
                msg += '\n\n建议：';
                for (let i = 0; i < this.aiActions.length; i++) {
                  msg += `\n${i + 1}. ${this.aiActions[i]}`;
                }
              }
              const src: string = this.aiSource === 'huawei-maas' ? '华为云大模型'
                : (this.aiSource === 'deepseek' ? '云端大模型' : '规则引擎');
              msg += `\n\n风险等级：${this.aiRisk || '—'}　来源：${src}`;
              if (this.aiLatency > 0) {
                msg += `　耗时 ${this.aiLatency}ms`;
              }
              promptAction.showDialog({ title: 'AI 辅助研判', message: msg, buttons: [{ text: '知道了', color: '#0B4F9B' }] });
            })
          }

          Row() {
            Text(this.carouselSource())
              .fontSize(10)
              .fontColor(this.themePal().blue)
            Blank()
            if (this.carouselHumidity().length > 0) {
              Text(this.carouselHumidity())
                .fontSize(10)
                .fontColor(this.themePal().muted)
            }
          }
          .width('100%')
        }
        .layoutWeight(1)
      }
      .width('100%')
      .padding(16)
      .backgroundColor(this.themePal().card)
      .borderRadius(16)
      .border({ width: 1, color: this.themePal().line })
      .margin({ left: 12, right: 12, top: 0, bottom: 14 })
    }
  }

  private thLabel(m: Measurement): string {
    if (m.source === 'device' && m.type === 'crack') {
      return `预警/紧急 ${settingsService.thresholdsFor(m.type)[0]}/${settingsService.thresholdsFor(m.type)[1]}`;
    }
    if (m.source === 'device' && m.type === 'vibration') {
      return '仅展示趋势，不参与分级';
    }
    if (m.type === 'temp') {
      return `关注/预警/紧急 ${settingsService.thresholdsFor(m.type).join(' / ')}`;
    }
    return settingsService.thresholdsFor(m.type).join('/');
  }

  private pointSource(pointId: string): string {
    const list: WorkOrder[] = orderService.byPoint(pointId);
    if (list.length > 0 && list[0].log.length > 0 && list[0].log[0].kind === '手动发起') {
      return '巡检手动上报';
    }
    return '传感器自动上报';
  }

  @Builder
  pointRow(m: Measurement) {
    Column({ space: 5 }) {
      Row() {
        Text(this.pointTitle(m))
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.themePal().ink)
        Blank()
        Text(statusLabel(this.statusOfM(m), m.type))
          .fontSize(8)
          .fontColor(this.statusOfM(m) === 'normal' || this.statusOfM(m) === 'near' ? this.colorOf(statusColorKey(this.statusOfM(m), m.type)) : Color.White)
          .backgroundColor(this.colorOf(statusColorKey(this.statusOfM(m), m.type)))
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .borderRadius(5)
      }
      .width('100%')

      if (m.source === 'device' && m.pointId === 'JX-A-F01-W01') {
        if (this.deviceTiltB() === undefined) {
          Text(this.deviceTiltBLabel())
            .fontSize(9)
            .fontColor(this.themePal().faint)
            .width('100%')
        } else {
          Text(this.deviceTiltBLabel())
            .fontSize(9)
            .fontColor(this.themePal().muted)
            .width('100%')
        }
      }
      if (m.source === 'device' && m.type === 'crack') {
        Text('量程 0~10 mm')
          .fontSize(9)
          .fontColor(this.themePal().muted)
          .width('100%')
      }
      if (m.source === 'device' && m.type === 'temp' && m.humidity !== undefined) {
        Text(`湿度 ${m.humidity} %RH`)
          .fontSize(9)
          .fontColor(this.themePal().muted)
          .width('100%')
      }

      Text(`${buildingName(m.buildingId)} · ${m.floor}F 安装 · ${typeName(m.type)}`)
        .fontSize(9)
        .fontColor(this.themePal().muted)
        .width('100%')

      Row() {
        Text(m.value === null ? '--' : `${m.value} ${safeUnit(m.type)}`)
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.colorOf(statusColorKey(this.statusOfM(m), m.type)))
        Text(`阈值 ${this.thLabel(m)}`)
          .fontSize(8)
          .fontColor(this.themePal().faint)
          .margin({ left: 8 })
        Blank()
        Text(m.source === 'device' ? '外接供电' : `电量 ${Math.round(m.battery)}%`)
          .fontSize(9)
          .fontColor(m.source !== 'device' && m.battery < 20 ? this.themePal().orange : this.themePal().muted)
      }
      .width('100%')

      Row({ space: 6 }) {
        Text(this.pointSource(m.pointId))
          .fontSize(8)
          .fontColor(this.themePal().purple)
          .backgroundColor(this.themePal().purpleSoft)
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .borderRadius(5)
        Text(causeTag(m.type, !m.online))
          .fontSize(8)
          .fontColor(this.themePal().muted)
          .backgroundColor(this.themePal().soft)
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .borderRadius(5)
        Text(groupLabel(m.pointId))
          .fontSize(8)
          .fontColor(this.themePal().blue)
          .backgroundColor(this.themePal().blueSoft)
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .borderRadius(5)
      }
      .width('100%')
    }
    .width('100%')
    .padding(11)
    .backgroundColor(this.recentlyChanged(m.pointId) ? this.themePal().blueSoft : this.themePal().card)
    .borderRadius(12)
    .border({
      width: 1,
      color: this.recentlyChanged(m.pointId) ? this.themePal().blue : this.themePal().line
    })
    .onClick(() => {
      this.onOpenPoint(m.pointId);
    })
  }

  @Builder
  listView() {
    Column({ space: 8 }) {
      if (this.filtered().length === 0) {
        Text('没有符合筛选条件的测点')
          .fontSize(11)
          .fontColor(this.themePal().faint)
          .width('100%')
          .textAlign(TextAlign.Center)
          .padding(24)
      }
      ForEach(this.filtered(), (m: Measurement) => {
        this.pointRow(m)
      }, (m: Measurement) => {
        const st: PointStatus = statusOf(m, settingsService.thresholdsFor(m.type));
        return `${m.pointId}_${m.value}_${st}_${Math.round(m.battery)}_${m.source}`;
      })
    }
    .width('100%')
    .padding({ left: 12, right: 12 })
  }

  // ---------------- 板块E 刷新控制 ----------------

  private linkStale(): boolean {
    const version: number = this.linkVersion;
    return version >= 0 && USE_DEVICE && this.linkRepo !== undefined && this.linkRepo.isLinkStale(5);
  }

  private linkLabel(): string {
    if (this.linkStale()) {
      return '等待数据';
    }
    const link: string = this.linkRepo === undefined ? '' : this.linkRepo.linkType();
    if (link === 'udp') {
      return '无线链路';
    }
    if (link === 'serial') {
      return '串口链路';
    }
    // 云端模式：数据经 iotda_bridge 中转到云端，本地无串口/无线直连
    if (USE_CLOUD) {
      const fb: boolean = this.cloudFallback === true;
      return fb ? '本地链路' : '云端链路';
    }
    return '等待数据';
  }

  private linkColor(): string {
    if (this.linkStale() || this.linkLabel() === '等待数据') {
      return this.themePal().muted;
    }
    return this.linkLabel() === '无线链路' ? this.themePal().mint : this.themePal().blue;
  }

  @Builder
  refreshBar() {
    Row() {
      Text(`最后更新：${agoText(this.lastUpdateTs)}`)
        .fontSize(9)
        .fontColor(this.themePal().muted)
      Blank()
      Text(USE_DEVICE ? '自动刷新 1s' : (this.period === 'off' ? '自动刷新已关闭' : `自动刷新 ${this.period}`))
        .fontSize(9)
        .fontColor(!USE_DEVICE && this.period === 'off' ? this.themePal().orange : this.themePal().mint)
        .onClick(() => {
          if (USE_DEVICE) {
            return;
          }
          // 循环切换 30s → 1min → 5min → 关闭
          const next: string = this.period === '30s' ? '1min' : (this.period === '1min' ? '5min' : (this.period === '5min' ? 'off' : '30s'));
          settingsService.setRefreshPeriod(next as RefreshPeriod);
          AppStorage.setOrCreate('refreshPeriod', next);
        })
      if (USE_DEVICE) {
        Text(this.linkLabel())
          .fontSize(10)
          .fontColor(this.linkColor())
          .backgroundColor(this.themePal().soft)
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .borderRadius(10)
      }
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 6, bottom: 2 })
  }

  @Builder
  linkWarningBar() {
    if (USE_DEVICE && this.linkStale()) {
      Row({ space: 6 }) {
        Text(this.cloudFallback ? '本地网关未连接，请检查网关窗口' : '数据链路中断，正在重连…')
          .fontSize(10)
          .fontColor(this.themePal().orange)
          .layoutWeight(1)
      }
      .width('100%')
      .padding({ left: 10, right: 10, top: 7, bottom: 7 })
      .backgroundColor(this.themePal().amberSoft)
      .borderRadius(8)
      .margin({ left: 12, right: 12, top: 4, bottom: 4 })
    }
  }

  @Builder
  locationTaskCard() {
    Row({ space: 10 }) {
      Column() {}
        .width(4)
        .height(42)
        .borderRadius(2)
        .backgroundColor(this.themePal().blue)

      Column({ space: 4 }) {
        Row() {
          Text('建筑与测点查询')
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.themePal().ink)
          Blank()
          Text(`${this.filtered().length} 个测点`)
            .fontSize(10)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.themePal().blue)
        }
        .width('100%')
        Text('搜索位置 · 建筑 / 楼层 / 类型 / 状态筛选')
          .fontSize(9)
          .fontColor(this.themePal().muted)
          .width('100%')
        Row() {
          Text(this.viewMode === 'building' ? '建筑概览' : '测点列表')
            .fontSize(8)
            .fontColor(this.themePal().ink3)
          Blank()
          Text('进入查询 ›')
            .fontSize(9)
            .fontColor(this.themePal().blue)
        }
        .width('100%')
      }
      .layoutWeight(1)

      Text('›')
        .fontSize(18)
        .fontColor(this.themePal().faint)
    }
    .width('100%')
    .padding(13)
    .backgroundColor(this.themePal().card)
    .borderRadius(14)
    .border({ width: 1, color: this.themePal().line })
    .margin({ left: 12, right: 12, top: 0, bottom: 24 })
    .onClick(() => {
      this.locationDetail = true;
    })
  }

  @Builder
  locationDetailContent() {
    Scroll() {
      Column({ space: 10 }) {
        this.searchArea()
        this.viewToggle()

        if (this.viewMode === 'building') {
          Column({ space: 8 }) {
            ForEach(BUILDINGS, (b: BuildingInfo) => {
              this.buildingCard(b)
            }, (b: BuildingInfo) =>
              `${b.id}_${this.buildingRisk(b.id)}_${this.buildingStat(b.id)[0]}_${this.buildingStat(b.id)[1]}`)
          }
          .width('100%')
          .padding({ left: 12, right: 12 })
        } else {
          this.listView()
        }

        Text('监测页仅作查看研判与发起工单；认领、处置、闭环请前往待办 Tab')
          .fontSize(8)
          .fontColor(this.themePal().faint)
          .width('100%')
          .textAlign(TextAlign.Center)
          .padding({ bottom: 16 })
      }
      .width('100%')
    }
    .layoutWeight(1)
    .scrollBar(BarState.Off)
    .align(Alignment.Top)
  }

  build() {
    Column() {
      if (this.locationDetail) {
        Row({ space: 12 }) {
          Text('‹ 返回')
            .fontSize(12)
            .fontColor(this.themePal().blue)
            .onClick(() => {
              this.locationDetail = false;
              this.buildingFilterExpanded = false;
              this.floorFilterExpanded = false;
              this.typeFilterExpanded = false;
              this.statusFilterExpanded = false;
            })
          Text('建筑与测点查询')
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.themePal().ink)
          Blank()
          Text(`${this.filtered().length} 个测点`)
            .fontSize(9)
            .fontColor(this.themePal().muted)
        }
        .width('100%')
        .height(50)
        .padding({ left: 16, right: 16 })
        .backgroundColor(this.themePal().card)
      } else {
        PhotoPageHeader({
          title: '监测态势',
          subtitle: '全局观测 · 风险识别 · 发起工单',
          kind: 'campus',
          badge: `${this.display.length} 测点`,
          themeVersion: this.themeVersion,
          showThemeToggle: true
        })
      }

      this.refreshBar()
      this.linkWarningBar()

      if (this.locationDetail) {
        this.locationDetailContent()
      } else {
        // 紧急告警与总览指标保留在监测主页；位置查询作为独立入口。
        this.urgentBanner()
        this.statsRow()
        this.locationTaskCard()
        this.nodeCarousel()
      }
    }
    .width('100%')
    .height('100%')
    .opacity(this.themeVersion >= 0 ? 1 : 1)
  }
}
