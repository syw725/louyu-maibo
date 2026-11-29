/**
 * 统计分析 —— 独立第四页（文档 Tab3）
 *
 * 基于全系统预警、告警、工单、巡检、设备在线记录做整体统计与可视化。
 * 全局维度，不含个人排行；一线只读，主管可导出报告。
 *
 * 板块A 全局总览指标 / B 预警&告警趋势（日/周/月+解读）/ C 告警分布（建筑柱状+类型饼图+原因饼图）/
 * D 工单处置全局时效 / E 设备健康 / F 巡检统计 / G 报告导出（主管专属）/ H 归档台账（全局逐条检索）。
 *
 * 归属：C
 */

import {
  Measurement, MeasurementQuery, BUILDINGS, BuildingInfo, buildingName, displayNameOf
} from '../data/IMeasurementRepo';
import { RepoFactory } from '../data/RepoFactory';
import { WorkOrder, orderService, typeName, levelName, statusName } from '../service/OrderService';
import { patrolService, PatrolTask } from '../service/PatrolService';
import { settingsService } from '../service/SettingsService';
import { userService } from '../service/UserService';
import { pal, Pal } from '../common/Theme';
import { PhotoPageHeader } from '../common/PhotoPageHeader';
import { fileIo } from '@kit.CoreFileKit';
import { promptAction } from '@kit.ArkUI';

@Component
export struct StatsView {
  @Prop @Watch('onThemeChange') themeVersion: number = 0;
  @Prop @Watch('onActiveChange') active: boolean = false;
  @State orders: WorkOrder[] = [];
  @State measures: Measurement[] = [];
  @State patrols: PatrolTask[] = [];
  @State ver: number = 0;

  @State detailKey: string = '';

  // 归档台账本地筛选
  @State ledType: string = '全部';
  @State ledResult: string = '全部';
  @State ledExpanded: string = '';
  @State ledShowAll: boolean = false;

  private orderHandle: number = -1;
  private patrolHandle: number = -1;
  private measureHandle: number = -1;

  // 画布
  private s1: RenderingContextSettings = new RenderingContextSettings(true);
  private trendCtx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.s1);
  private s6: RenderingContextSettings = new RenderingContextSettings(true);
  private weekTrendCtx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.s6);
  private s7: RenderingContextSettings = new RenderingContextSettings(true);
  private monthTrendCtx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.s7);
  private s2: RenderingContextSettings = new RenderingContextSettings(true);
  private barCtx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.s2);
  private s3: RenderingContextSettings = new RenderingContextSettings(true);
  private typeCtx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.s3);
  private s4: RenderingContextSettings = new RenderingContextSettings(true);
  private causeCtx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.s4);
  private s5: RenderingContextSettings = new RenderingContextSettings(true);
  private durCtx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.s5);
  private s8: RenderingContextSettings = new RenderingContextSettings(true);
  private durCtx2: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.s8);
  private r1: boolean = false;
  private r6: boolean = false;
  private r7: boolean = false;
  private r2: boolean = false;
  private r3: boolean = false;
  private r4: boolean = false;
  private r5: boolean = false;
  private r8: boolean = false;

  private themePal(): Pal {
    const version: number = this.themeVersion;
    return version >= 0 ? pal() : new Pal();
  }

  private onThemeChange(): void {
    if (this.active) {
      this.drawAll();
    }
  }

  private onActiveChange(): void {
    if (this.active) {
      this.orders = orderService.all();
      this.patrols = patrolService.all();
      RepoFactory.get().query({} as MeasurementQuery).then((list: Measurement[]) => {
        if (this.active) {
          this.measures = list;
          this.ver++;
        }
      });
      this.drawAll();
    }
  }

  aboutToAppear(): void {
    this.orderHandle = orderService.subscribe((list: WorkOrder[]) => {
      if (!this.active) {
        return;
      }
      this.orders = list;
      this.ver++;
      this.drawAll();
    });
    this.patrolHandle = patrolService.subscribe(() => {
      if (!this.active) {
        return;
      }
      this.patrols = patrolService.all();
      this.ver++;
    });
    this.measureHandle = RepoFactory.get().subscribe({} as MeasurementQuery, (list: Measurement[]) => {
      if (!this.active) {
        return;
      }
      this.measures = list;
      this.ver++;
    });
  }

  aboutToDisappear(): void {
    orderService.unsubscribe(this.orderHandle);
    patrolService.unsubscribe(this.patrolHandle);
    RepoFactory.get().unsubscribe(this.measureHandle);
  }

  /** 全局统计始终基于全部工单 */
  private fOrders(): WorkOrder[] {
    return this.orders.slice();
  }

  private activeOrders(): WorkOrder[] {
    const out: WorkOrder[] = [];
    const all: WorkOrder[] = this.fOrders();
    for (let i = 0; i < all.length; i++) {
      if (all[i].status === 'unclaimed' || all[i].status === 'processing' || all[i].status === 'review') {
        out.push(all[i]);
      }
    }
    return out;
  }

  /** 板块H 归档台账：已闭环 + 误报归档，按页面级筛选 + 类型 + 结果 */
  private ledger(): WorkOrder[] {
    const out: WorkOrder[] = [];
    for (let i = 0; i < this.fOrders().length; i++) {
      const o: WorkOrder = this.fOrders()[i];
      const archived: boolean = o.status === 'closed' || o.status === 'false_alarm';
      if (!archived) {
        continue;
      }
      if (this.ledType !== '全部' && typeName(o.type) !== this.ledType) {
        continue;
      }
      if (this.ledResult === '误报归档') {
        if (o.status !== 'false_alarm') {
          continue;
        }
      } else if (this.ledResult === '已闭环') {
        if (o.status !== 'closed') {
          continue;
        }
      }
      out.push(o);
    }
    out.sort((a: WorkOrder, b: WorkOrder) => b.archivedTs - a.archivedTs);
    return out;
  }

  /** 台账行时间：归档时间，缺失时退回触发时间 */
  private ledTs(o: WorkOrder): number {
    return o.archivedTs > 0 ? o.archivedTs : o.firstTs;
  }

  private fmtLedTs(ts: number): string {
    const d: Date = new Date(ts);
    const p = (n: number): string => (n < 10 ? `0${n}` : `${n}`);
    return `${d.getMonth() + 1}/${p(d.getDate())} ${p(d.getHours())}:${p(d.getMinutes())}`;
  }

  private causeOf(o: WorkOrder): string {
    if (o.type === 'tilt') {
      return '大风扰动';
    }
    if (o.type === 'vibration') {
      return '车辆震动';
    }
    if (o.type === 'crack') {
      return '结构形变';
    }
    return '供电不稳';
  }

  private offlineCount(): number {
    let n: number = 0;
    for (let i = 0; i < this.measures.length; i++) {
      if (!this.measures[i].online) {
        n++;
      }
    }
    return n;
  }

  private lowBatteryCount(): number {
    let n: number = 0;
    for (let i = 0; i < this.measures.length; i++) {
      if (this.measures[i].source !== 'device' && this.measures[i].online && this.measures[i].battery < 20) {
        n++;
      }
    }
    return n;
  }

  // ---------------- 板块A 全局总览指标 ----------------

  private mTotalWarn(): number { return this.activeOrders().length; }
  private mHistoryTotal(): number { return this.fOrders().length; }
  private mHistoryAlarmCount(): number {
    let n: number = 0;
    const l = this.fOrders();
    for (let i = 0; i < l.length; i++) {
      if (l[i].level >= 2) {
        n++;
      }
    }
    return n;
  }
  private mAlarmCount(): number {
    let n: number = 0;
    const l = this.activeOrders();
    for (let i = 0; i < l.length; i++) {
      if (l[i].level >= 2) {
        n++;
      }
    }
    return n;
  }
  private mUrgent(): number {
    let n: number = 0;
    const l = this.activeOrders();
    for (let i = 0; i < l.length; i++) {
      if (l[i].level >= 3) {
        n++;
      }
    }
    return n;
  }
  private mGeneral(): number {
    let n: number = 0;
    const l = this.activeOrders();
    for (let i = 0; i < l.length; i++) {
      if (l[i].level < 3) {
        n++;
      }
    }
    return n;
  }
  private mFalse(): number {
    let n: number = 0;
    const l = this.fOrders();
    for (let i = 0; i < l.length; i++) {
      if (l[i].status === 'false_alarm') {
        n++;
      }
    }
    return n;
  }
  private mFalseRate(): string {
    const t: number = this.mHistoryTotal();
    return t === 0 ? '--' : `${Math.round(this.mFalse() * 100 / t)}%`;
  }
  private mClosed(): number {
    let n: number = 0;
    const l = this.fOrders();
    for (let i = 0; i < l.length; i++) {
      if (l[i].status === 'closed') {
        n++;
      }
    }
    return n;
  }
  private mTimeout(): number {
    let n: number = 0;
    const l = this.fOrders();
    for (let i = 0; i < l.length; i++) {
      if (l[i].timeoutStage > 0) {
        n++;
      }
    }
    return n;
  }
  private mAvgCloseText(): string {
    let sum: number = 0;
    let n: number = 0;
    const l = this.fOrders();
    for (let i = 0; i < l.length; i++) {
      const o: WorkOrder = l[i];
      if ((o.status === 'closed' || o.status === 'false_alarm') && o.archivedTs > o.firstTs) {
        sum += Math.round((o.archivedTs - o.firstTs) / 60000);
        n++;
      }
    }
    return n === 0 ? '--' : `${Math.round(sum / n)} 分钟`;
  }
  private mAvgClaimText(): string {
    let sum: number = 0;
    let n: number = 0;
    const l = this.fOrders();
    for (let i = 0; i < l.length; i++) {
      const o: WorkOrder = l[i];
      if (o.claimedTs > 0 && o.claimedTs >= o.firstTs) {
        sum += Math.round((o.claimedTs - o.firstTs) / 60000);
        n++;
      }
    }
    return n === 0 ? '--' : `${Math.round(sum / n)} 分钟`;
  }
  private mTimeoutRate(): string {
    const t: number = this.mHistoryTotal();
    return t === 0 ? '--' : `${Math.round(this.mTimeout() * 100 / t)}%`;
  }
  private mOnlineRate(): string {
    if (this.measures.length === 0) {
      return '--';
    }
    return `${Math.round((this.measures.length - this.offlineCount()) * 100 / this.measures.length)}%`;
  }

  // ---------------- 板块B 趋势数据 ----------------

  private bucketCount(mode: string): number {
    return mode === '按日' ? 7 : (mode === '按周' ? 4 : 6);
  }

  /** 趋势图 X 轴时间标签：按粒度生成对应刻度 */
  private trendXLabels(mode: string): string[] {
    const now: Date = new Date();
    const fmt = (d: Date): string => `${d.getMonth() + 1}/${d.getDate()}`;
    const out: string[] = [];
    const n: number = this.bucketCount(mode);
    if (mode === '按日') {
      const mid: Date = new Date(now.getTime() - Math.floor(n / 2) * 86400000);
      const first: Date = new Date(now.getTime() - (n - 1) * 86400000);
      out.push(fmt(first), fmt(mid), '今天');
    } else if (mode === '按周') {
      out.push(`${n} 周前`, `${Math.ceil(n / 2)} 周前`, '本周');
    } else {
      for (let i = n - 1; i >= 0; i--) {
        const d: Date = new Date(now.getFullYear(), now.getMonth() - i, 1);
        out.push(`${d.getMonth() + 1}月`);
      }
    }
    return out;
  }

  /** 每桶 [预警数, 告警数(≥2)]，时间正序 */
  private trendBuckets(mode: string): number[][] {
    const n: number = this.bucketCount(mode);
    const now: number = Date.now();
    const out: number[][] = [];
    const list: WorkOrder[] = this.fOrders();
    for (let b = 0; b < n; b++) {
      let start: number = 0;
      let end: number = 0;
      if (mode === '按日') {
        const d: Date = new Date();
        d.setHours(0, 0, 0, 0);
        end = d.getTime() - (n - 1 - b) * 86400000 + 86400000;
        start = end - 86400000;
      } else if (mode === '按周') {
        end = now - (n - 1 - b) * 7 * 86400000;
        start = end - 7 * 86400000;
      } else {
        const d: Date = new Date();
        d.setDate(1);
        d.setHours(0, 0, 0, 0);
        end = d.getTime();
        const dm: Date = new Date(d.getTime());
        dm.setMonth(dm.getMonth() + (b - n + 2));
        end = dm.getTime();
        const startD: Date = new Date(end);
        startD.setMonth(startD.getMonth() - 1);
        start = startD.getTime();
      }
      let w: number = 0;
      let a: number = 0;
      for (let i = 0; i < list.length; i++) {
        const ts: number = list[i].firstTs;
        if (ts >= start && ts < end) {
          w++;
          if (list[i].level >= 2) {
            a++;
          }
        }
      }
      out.push([w, a]);
    }
    return out;
  }

  /** 趋势解读文字 */
  private trendInsight(mode: string): string {
    const b: number[][] = this.trendBuckets(mode);
    const n: number = b.length;
    let firstHalf: number = 0;
    let secondHalf: number = 0;
    for (let i = 0; i < n; i++) {
      if (i < Math.floor(n / 2)) {
        firstHalf += b[i][0];
      } else {
        secondHalf += b[i][0];
      }
    }
    const label: string = mode === '按日' ? '近一周' : (mode === '按周' ? '近一月' : '近半年');
    if (firstHalf === 0 && secondHalf === 0) {
      return `${label}无新增预警记录，整体风险平稳。`;
    }
    if (firstHalf === 0) {
      return `${label}预警集中在最近时段，共 ${secondHalf} 起，请关注风险上升趋势。`;
    }
    const delta: number = Math.round((secondHalf - firstHalf) * 100 / firstHalf);
    if (delta >= 20) {
      return `${label}预警整体呈上升趋势（后段 ${secondHalf} 起，较前段 +${delta}%），建议加密巡检与观测。`;
    }
    if (delta <= -20) {
      return `${label}预警整体呈下降趋势（后段 ${secondHalf} 起，较前段 ${delta}%），风险处置见效。`;
    }
    return `${label}预警量基本平稳（前段 ${firstHalf} 起 / 后段 ${secondHalf} 起），无明显趋势变化。`;
  }

  // ---------------- 板块C 分布数据 ----------------

  private buildingAlarmCounts(): number[] {
    const out: number[] = [];
    const list: WorkOrder[] = this.fOrders();
    for (let b = 0; b < BUILDINGS.length; b++) {
      let n: number = 0;
      for (let i = 0; i < list.length; i++) {
        if (list[i].buildingId === BUILDINGS[b].id && list[i].level >= 2) {
          n++;
        }
      }
      out.push(n);
    }
    return out;
  }

  private typeCounts(): number[] {
    const out: number[] = [0, 0, 0, 0]; // 倾角/裂缝/加速度/温湿度
    const list: WorkOrder[] = this.fOrders();
    for (let i = 0; i < list.length; i++) {
      const t: string = list[i].type;
      if (t === 'tilt') {
        out[0]++;
      } else if (t === 'crack') {
        out[1]++;
      } else {
        out[2]++;
      }
    }
    return out;
  }

  private causeCounts(): number[] {
    const out: number[] = [0, 0, 0, 0]; // 大风扰动/车辆震动/结构形变/供电不稳
    const list: WorkOrder[] = this.fOrders();
    for (let i = 0; i < list.length; i++) {
      const c: string = this.causeOf(list[i]);
      if (c === '大风扰动') {
        out[0]++;
      } else if (c === '车辆震动') {
        out[1]++;
      } else if (c === '结构形变') {
        out[2]++;
      } else {
        out[3]++;
      }
    }
    out[3] += this.offlineCount(); // 供电不稳：当前离线设备
    return out;
  }

  // ---------------- 板块D 各楼栋平均处置时长 ----------------

  private buildingAvgClose(): number[] {
    const out: number[] = [];
    const list: WorkOrder[] = this.fOrders();
    for (let b = 0; b < BUILDINGS.length; b++) {
      let sum: number = 0;
      let n: number = 0;
      for (let i = 0; i < list.length; i++) {
        const o: WorkOrder = list[i];
        if (o.buildingId === BUILDINGS[b].id &&
          (o.status === 'closed' || o.status === 'false_alarm') && o.archivedTs > o.firstTs) {
          sum += Math.round((o.archivedTs - o.firstTs) / 60000);
          n++;
        }
      }
      out.push(n === 0 ? 0 : Math.round(sum / n));
    }
    return out;
  }

  // ---------------- 画图 ----------------

  private drawAll(): void {
    this.drawTrendForMode('按日', this.trendCtx, this.r1);
    this.drawTrendForMode('按周', this.weekTrendCtx, this.r6);
    this.drawTrendForMode('按月', this.monthTrendCtx, this.r7);
    this.drawBuildingBar();
    this.drawTypePie();
    this.drawCausePie();
    this.drawDurBar(this.durCtx, this.r5, 0);
    this.drawDurBar(this.durCtx2, this.r8, 3);
  }

  private drawTrendForMode(mode: string, ctx: CanvasRenderingContext2D, ready: boolean): void {
    if (!ready) {
      return;
    }
    const w: number = ctx.width;
    const h: number = ctx.height;
    ctx.clearRect(0, 0, w, h);
    const data: number[][] = this.trendBuckets(mode);
    let maxV: number = 1;
    for (let i = 0; i < data.length; i++) {
      if (data[i][0] > maxV) {
        maxV = data[i][0];
      }
    }
    const padL: number = 4;
    const padR: number = 4;
    const padT: number = 14;
    const padB: number = 16;
    const plotW: number = w - padL - padR;
    const plotH: number = h - padT - padB;
    const step: number = plotW / Math.max(1, data.length - 1);
    const yOf = (v: number): number => padT + plotH * (1 - v / maxV);

    // 网格 + Y 轴刻度（0 / 半高 / 峰值）
    ctx.setLineDash([3, 3]);
    ctx.lineWidth = 1;
    ctx.strokeStyle = this.themePal().line;
    ctx.font = '8px sans-serif';
    ctx.textAlign = 'left';
    for (let k = 0; k <= 2; k++) {
      const y: number = padT + plotH * k / 2;
      ctx.beginPath();
      ctx.moveTo(padL, y);
      ctx.lineTo(padL + plotW, y);
      ctx.stroke();
      const tick: number = Math.round(maxV * (2 - k) / 2);
      ctx.fillStyle = this.themePal().faint;
      ctx.fillText(`${tick}`, padL + 1, y - 2);
    }
    ctx.setLineDash([]);

    // X 轴时间标签（首/中/尾 对齐到对应数据点）
    const labels: string[] = this.trendXLabels(mode);
    ctx.fillStyle = this.themePal().faint;
    ctx.textAlign = 'center';
    if (labels.length === 3) {
      ctx.fillText(labels[0], padL, h - 4);
      ctx.fillText(labels[1], padL + plotW / 2, h - 4);
      ctx.textAlign = 'right';
      ctx.fillText(labels[2], padL + plotW, h - 4);
    } else {
      // 按月：逐月标注
      for (let i = 0; i < labels.length && i < data.length; i++) {
        ctx.fillText(labels[i], padL + step * i, h - 4);
      }
    }
    ctx.textAlign = 'left';

    // 双线：预警（蓝）/ 告警≥2（橙）
    const lines: string[] = [this.themePal().blue, this.themePal().orange];
    for (let s = 0; s < 2; s++) {
      ctx.beginPath();
      for (let i = 0; i < data.length; i++) {
        const x: number = padL + step * i;
        const y: number = yOf(data[i][s]);
        if (i === 0) {
          ctx.moveTo(x, y);
        } else {
          ctx.lineTo(x, y);
        }
      }
      ctx.strokeStyle = lines[s];
      ctx.lineWidth = 2;
      ctx.lineJoin = 'round';
      ctx.stroke();
      ctx.fillStyle = lines[s];
      for (let i = 0; i < data.length; i++) {
        ctx.beginPath();
        ctx.arc(padL + step * i, yOf(data[i][s]), 2.5, 0, Math.PI * 2);
        ctx.fill();
      }
    }

    // 图例
    ctx.fillStyle = this.themePal().faint;
    ctx.textAlign = 'right';
    ctx.font = '9px sans-serif';
    ctx.fillText(`峰值 ${maxV}`, w - 2, 9);
  }

  @Builder
  trendLegend() {
    Row({ space: 14 }) {
      Row({ space: 5 }) {
        Circle()
          .width(5)
          .height(5)
          .fill(this.themePal().blue)
        Text('预警')
          .fontSize(13.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.themePal().blue)
      }
      Row({ space: 5 }) {
        Circle()
          .width(5)
          .height(5)
          .fill(this.themePal().orange)
        Text('告警(≥危险)')
          .fontSize(13.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.themePal().orange)
      }
    }
    .width('100%')
    .justifyContent(FlexAlign.Start)
  }

  /** 建筑简称（图表横轴用，避免全名重叠） */
  private buildingShort(id: string): string {
    if (id === 'JX-A') {
      return 'A教';
    }
    if (id === 'JX-B') {
      return 'B教';
    }
    if (id === 'SS-1') {
      return '寝1';
    }
    if (id === 'SS-2') {
      return '寝2';
    }
    if (id === 'CT') {
      return '餐厅';
    }
    if (id === 'TSG') {
      return '图书馆';
    }
    return id;
  }

  private drawBuildingBar(): void {
    if (!this.r2) {
      return;
    }
    const ctx = this.barCtx;
    const w: number = ctx.width;
    const h: number = ctx.height;
    ctx.clearRect(0, 0, w, h);
    const data: number[] = this.buildingAlarmCounts();
    let maxV: number = 1;
    for (let i = 0; i < data.length; i++) {
      if (data[i] > maxV) {
        maxV = data[i];
      }
    }
    const padB: number = 30;
    const padT: number = 12;
    const plotH: number = h - padB - padT;
    const slot: number = w / data.length;
    const barW: number = Math.min(28, slot * 0.5);
    const colors: string[] = [this.themePal().red, this.themePal().orange, this.themePal().amber, this.themePal().blue, this.themePal().purple, this.themePal().mint];
    ctx.font = '8px sans-serif';
    ctx.textAlign = 'center';
    for (let i = 0; i < data.length; i++) {
      const bh: number = Math.max(2, plotH * data[i] / maxV);
      const x: number = slot * i + (slot - barW) / 2;
      const y: number = padT + plotH - bh;
      ctx.fillStyle = colors[i % colors.length];
      ctx.beginPath();
      const r: number = Math.min(4, barW / 2);
      ctx.moveTo(x, padT + plotH);
      ctx.lineTo(x, y + r);
      ctx.arc(x + r, y + r, r, Math.PI, Math.PI * 1.5);
      ctx.lineTo(x + barW - r, y);
      ctx.arc(x + barW - r, y + r, r, Math.PI * 1.5, Math.PI * 2);
      ctx.lineTo(x + barW, padT + plotH);
      ctx.closePath();
      ctx.fill();
      ctx.fillStyle = this.themePal().ink;
      ctx.fillText(`${data[i]}`, slot * i + slot / 2, y - 3);
      ctx.fillStyle = this.themePal().muted;
      ctx.font = '24px sans-serif';
      ctx.fillText(i < BUILDINGS.length ? this.buildingShort(BUILDINGS[i].id) : `${i + 1}`,
        slot * i + slot / 2, h - 5);
      ctx.font = '8px sans-serif';
    }
  }

  private drawPie(ctx: CanvasRenderingContext2D, data: number[], labels: string[], colors: string[]): void {
    const w: number = ctx.width;
    const h: number = ctx.height;
    ctx.clearRect(0, 0, w, h);
    let total: number = 0;
    for (let i = 0; i < data.length; i++) {
      total += data[i];
    }
    const cx: number = h / 2;
    const cy: number = h / 2;
    const r: number = h / 2 - 6;
    if (total === 0) {
      ctx.beginPath();
      ctx.arc(cx, cy, r, 0, Math.PI * 2);
      ctx.fillStyle = this.themePal().soft;
      ctx.fill();
      ctx.font = '9px sans-serif';
      ctx.fillStyle = this.themePal().faint;
      ctx.textAlign = 'center';
      ctx.fillText('暂无数据', cx, cy + 3);
      return;
    }
    let ang: number = -Math.PI / 2;
    for (let i = 0; i < data.length; i++) {
      if (data[i] === 0) {
        continue;
      }
      const sweep: number = Math.PI * 2 * data[i] / total;
      ctx.beginPath();
      ctx.moveTo(cx, cy);
      ctx.arc(cx, cy, r, ang, ang + sweep);
      ctx.closePath();
      ctx.fillStyle = colors[i % colors.length];
      ctx.fill();
      ang += sweep;
    }
    // 中心白孔 → 甜甜圈
    ctx.beginPath();
    ctx.arc(cx, cy, r * 0.55, 0, Math.PI * 2);
    ctx.fillStyle = this.themePal().card;
    ctx.fill();
    ctx.font = '32px sans-serif';
    ctx.fillStyle = this.themePal().ink;
    ctx.textAlign = 'center';
    ctx.fillText(`${total}`, cx, cy + 3);

    // 图例
    const lx: number = h + 8;
    const lineHeight: number = 36;
    const legendHeight: number = labels.length * lineHeight;
    const firstLineY: number = (h - legendHeight) / 2 + 20;
    ctx.font = '30px sans-serif';
    ctx.textAlign = 'left';
    for (let i = 0; i < labels.length; i++) {
      const ly: number = firstLineY + i * lineHeight;
      ctx.fillStyle = colors[i % colors.length];
      ctx.fillRect(lx, ly - 12, 24, 24);
      ctx.fillStyle = this.themePal().muted;
      const pct: number = total === 0 ? 0 : Math.round(data[i] * 100 / total);
      ctx.fillText(`${labels[i]} ${data[i]}起 ${pct}%`, lx + 34, ly + 10);
    }
  }

  private drawTypePie(): void {
    if (!this.r3) {
      return;
    }
    this.drawPie(this.typeCtx, this.typeCounts(),
      ['倾角', '裂缝', '加速度', '温湿度'],
      [this.themePal().blue, this.themePal().mint, this.themePal().purple, this.themePal().amber]);
  }

  private drawCausePie(): void {
    if (!this.r4) {
      return;
    }
    this.drawPie(this.causeCtx, this.causeCounts(),
      ['大风扰动', '车辆震动', '结构形变', '供电不稳'],
      [this.themePal().blue, this.themePal().purple, this.themePal().orange, this.themePal().faint]);
  }

  private drawDurBar(ctx: CanvasRenderingContext2D, ready: boolean, start: number): void {
    if (!ready) {
      return;
    }
    const w: number = ctx.width;
    const h: number = ctx.height;
    ctx.clearRect(0, 0, w, h);
    const data: number[] = this.buildingAvgClose();
    const end: number = Math.min(start + 3, data.length);
    const count: number = end - start;
    if (count <= 0) {
      return;
    }
    let maxV: number = 1;
    for (let i = start; i < end; i++) {
      if (data[i] > maxV) {
        maxV = data[i];
      }
    }
    const padB: number = 58;
    const padT: number = 40;
    const plotH: number = h - padB - padT;
    const slot: number = w / count;
    const barW: number = Math.min(48, slot * 0.45);
    const colors: string[] = [this.themePal().mint, this.themePal().blue, this.themePal().orange, this.themePal().red, this.themePal().purple, this.themePal().amber];
    ctx.font = '32px sans-serif';
    ctx.textAlign = 'center';
    for (let i = start; i < end; i++) {
      const position: number = i - start;
      const bh: number = data[i] === 0 ? 2 : Math.max(3, plotH * data[i] / maxV);
      const x: number = slot * position + (slot - barW) / 2;
      const y: number = padT + plotH - bh;
      ctx.fillStyle = data[i] === 0 ? this.themePal().line : colors[i % colors.length];
      ctx.fillRect(x, y, barW, bh);
      ctx.fillStyle = this.themePal().ink;
      ctx.fillText(data[i] === 0 ? '无数据' : `${data[i]} 分钟`, slot * position + slot / 2, y - 7);
      ctx.fillStyle = this.themePal().muted;
      ctx.font = '40px sans-serif';
      ctx.fillText(i < BUILDINGS.length ? this.buildingShort(BUILDINGS[i].id) : `${i + 1}`,
        slot * position + slot / 2, h - 7);
      ctx.font = '32px sans-serif';
    }
  }

  // ---------------- 板块E 设备健康 ----------------

  /** 测点维度在线率排行（升序，最差在前） */
  private onlineRank(): Measurement[] {
    const out: Measurement[] = this.measures.slice();
    out.sort((a: Measurement, b: Measurement) => {
      const ra: number = a.online ? 1 : 0;
      const rb: number = b.online ? 1 : 0;
      if (ra !== rb) {
        return ra - rb;
      }
      return a.battery - b.battery;
    });
    return out.slice(0, 8);
  }

  private focusDevices(): Measurement[] {
    const out: Measurement[] = [];
    for (let i = 0; i < this.measures.length; i++) {
      const m: Measurement = this.measures[i];
      if (!m.online || (m.source !== 'device' && m.battery < 20)) {
        out.push(m);
      }
    }
    return out;
  }

  // ---------------- 板块F 巡检统计 ----------------

  private patrolStat(): number[] {
    let done: number = 0;
    let undone: number = 0;
    let risk: number = 0;
    for (let i = 0; i < this.patrols.length; i++) {
      const t: PatrolTask = this.patrols[i];
      if (t.status === '已完成') {
        done++;
      } else {
        undone++;
      }
      if (t.foundRisk) {
        risk++;
      }
    }
    return [this.patrols.length, done, undone, risk];
  }

  // ---------------- 板块G 报告导出（主管专属） ----------------

  private exportReport(kind: string): void {
    if (!userService.isSupervisor()) {
      return;
    }
    const me = userService.me();
    const actor: string = me === undefined ? '' : me.name;
    let text: string = `校园建筑健康状态监测与预警系统 · 统计分析报告\n`;
    text += `生成时间：${new Date().toLocaleString()}\n`;
    text += `统计范围：全部数据\n\n`;
    text += `一、全局总览\n`;
    text += `当前未闭环告警 ${this.mTotalWarn()} 起，其中告警(≥危险) ${this.mAlarmCount()} 起、紧急 ${this.mUrgent()} 起、一般 ${this.mGeneral()} 起；历史误报 ${this.mFalse()} 起（占比 ${this.mFalseRate()}）\n`;
    text += `历史工单总量 ${this.mHistoryTotal()}，已闭环 ${this.mClosed()}，超时 ${this.mTimeout()}，平均闭环时长 ${this.mAvgCloseText()}\n`;
    text += `设备 ${this.measures.length} 台，在线率 ${this.mOnlineRate()}，当前离线 ${this.offlineCount()} 台\n\n`;
    text += `二、趋势解读\n${this.trendInsight('按日')}\n\n`;
    text += `三、告警分布（按建筑）\n`;
    for (let i = 0; i < BUILDINGS.length; i++) {
      text += `${BUILDINGS[i].name}：${this.buildingAlarmCounts()[i]} 起\n`;
    }
    text += `\n四、工单时效\n平均认领 ${this.mAvgClaimText()}，平均闭环 ${this.mAvgCloseText()}，超时率 ${this.mTimeoutRate()}\n\n`;
    text += `五、巡检\n任务 ${this.patrolStat()[0]} 项，完成 ${this.patrolStat()[1]}，未完成 ${this.patrolStat()[2]}，发现隐患 ${this.patrolStat()[3]}\n`;
    try {
      const ctx = this.getUIContext().getHostContext();
      if (ctx === undefined || ctx === null) {
        return;
      }
      if (kind === 'csv') {
        let csv: string = '建筑,告警数量,平均闭环时长(分钟)\n';
        const bc: number[] = this.buildingAlarmCounts();
        const ba: number[] = this.buildingAvgClose();
        for (let i = 0; i < BUILDINGS.length; i++) {
          csv += `${BUILDINGS[i].name},${bc[i]},${ba[i]}\n`;
        }
        const path: string = `${ctx.cacheDir}/统计原始数据.csv`;
        const file: fileIo.File = fileIo.openSync(path, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
        fileIo.writeSync(file.fd, `\uFEFF${csv}`);
        fileIo.closeSync(file);
        promptAction.showToast({ message: '已导出原始统计数据表（CSV/Excel）' });
      } else {
        const path: string = `${ctx.cacheDir}/统计分析报告.txt`;
        const file: fileIo.File = fileIo.openSync(path, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
        fileIo.writeSync(file.fd, text);
        fileIo.closeSync(file);
        promptAction.showToast({ message: '综合分析报告已导出（演示版文本格式）' });
      }
      settingsService.addAudit(actor, '报表导出', `导出统计分析${kind === 'csv' ? '原始数据表' : '综合报告'}`);
    } catch (_) {
      promptAction.showToast({ message: '导出失败，请重试' });
    }
  }

  // ---------------- UI ----------------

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
    if (key === 'purple') {
      return p.purple;
    }
    if (key === 'faint') {
      return p.faint;
    }
    return p.muted;
  }

  @Builder
  sectionTitle(title: string, note: string) {
    Row() {
      Text(title)
        .fontSize(13)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.themePal().ink)
      Blank()
      Text(note)
        .fontSize(8)
        .fontColor(this.themePal().faint)
    }
    .width('100%')
  }

  @Builder
  metricCell(label: string, value: string, colorKey: string) {
    Column({ space: 2 }) {
      Text(value)
        .fontSize(15)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.colorOf(colorKey))
      Text(label)
        .fontSize(8)
        .fontColor(this.themePal().muted)
    }
    .layoutWeight(1)
    .padding({ top: 8, bottom: 8 })
    .backgroundColor(this.themePal().soft)
    .borderRadius(10)
  }

  @Builder
  overviewCard() {
    Column({ space: 8 }) {
      this.sectionTitle('全局总览', '当前未闭环告警 · 历史工单 · 设备')

      Row({ space: 6 }) {
        this.metricCell('当前未闭环', `${this.mTotalWarn()}`, 'blue')
        this.metricCell('当前告警', `${this.mAlarmCount()}`, 'orange')
        this.metricCell('当前紧急', `${this.mUrgent()}`, 'red')
      }
      .width('100%')

      Row({ space: 6 }) {
        this.metricCell('当前一般告警', `${this.mGeneral()}`, 'amber')
        this.metricCell('历史误报', `${this.mFalse()}`, 'purple')
        this.metricCell('历史误报占比', this.mFalseRate(), 'purple')
      }
      .width('100%')

      Row({ space: 6 }) {
        this.metricCell('历史工单总量', `${this.mHistoryTotal()}`, 'blue')
        this.metricCell('已闭环', `${this.mClosed()}`, 'mint')
        this.metricCell('超时工单', `${this.mTimeout()}`, 'red')
        this.metricCell('平均闭环', this.mAvgCloseText(), 'mint')
      }
      .width('100%')

      Row({ space: 6 }) {
        this.metricCell('设备总数', `${this.measures.length}`, 'blue')
        this.metricCell('在线率', this.mOnlineRate(), 'mint')
        this.metricCell('当前离线', `${this.offlineCount()}`, 'faint')
      }
      .width('100%')
    }
    .width('100%')
    .padding(14)
    .backgroundColor(this.themePal().card)
    .borderRadius(16)
    .border({ width: 1, color: this.themePal().line })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  trendCard() {
    Column({ space: 8 }) {
      this.sectionTitle('预警 & 告警趋势分析', '日 / 周 / 月趋势对比')

      Column({ space: 5 }) {
        Text('按日趋势 · 近 7 天')
          .fontSize(10)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.themePal().ink3)
        this.trendLegend()
        Canvas(this.trendCtx)
          .width('100%')
          .height(120)
          .onReady(() => {
            this.r1 = true;
            this.drawTrendForMode('按日', this.trendCtx, this.r1);
          })
        Text(this.trendInsight('按日'))
          .fontSize(9)
          .fontColor(this.themePal().muted)
          .width('100%')
      }
      .width('100%')
      .padding(9)
      .backgroundColor(this.themePal().soft)
      .borderRadius(10)

      Column({ space: 5 }) {
        Text('按周趋势 · 近 4 周')
          .fontSize(10)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.themePal().ink3)
        this.trendLegend()
        Canvas(this.weekTrendCtx)
          .width('100%')
          .height(120)
          .onReady(() => {
            this.r6 = true;
            this.drawTrendForMode('按周', this.weekTrendCtx, this.r6);
          })
        Text(this.trendInsight('按周'))
          .fontSize(9)
          .fontColor(this.themePal().muted)
          .width('100%')
      }
      .width('100%')
      .padding(9)
      .backgroundColor(this.themePal().soft)
      .borderRadius(10)

      Column({ space: 5 }) {
        Text('按月趋势 · 近 6 个月')
          .fontSize(10)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.themePal().ink3)
        this.trendLegend()
        Canvas(this.monthTrendCtx)
          .width('100%')
          .height(120)
          .onReady(() => {
            this.r7 = true;
            this.drawTrendForMode('按月', this.monthTrendCtx, this.r7);
          })
        Text(this.trendInsight('按月'))
          .fontSize(9)
          .fontColor(this.themePal().muted)
          .width('100%')
      }
      .width('100%')
      .padding(9)
      .backgroundColor(this.themePal().soft)
      .borderRadius(10)
    }
    .width('100%')
    .padding(14)
    .backgroundColor(this.themePal().card)
    .borderRadius(16)
    .border({ width: 1, color: this.themePal().line })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  distCard() {
    Column({ space: 8 }) {
      this.sectionTitle('告警分布分析', '楼栋 · 类型 · 原因')

      Text('按建筑分组告警数量（柱状图）')
        .fontSize(10)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.themePal().ink3)
        .width('100%')
      Canvas(this.barCtx)
        .width('100%')
        .height(155)
        .margin({ bottom: 10 })
        .onReady(() => {
          this.r2 = true;
          this.drawBuildingBar();
        })

      Text('按传感器类型占比（含温湿度）')
        .fontSize(10)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.themePal().ink3)
        .width('100%')
      Canvas(this.typeCtx)
        .width('100%')
        .height(150)
        .margin({ bottom: 10 })
        .onReady(() => {
          this.r3 = true;
          this.drawTypePie();
        })

      Text('按告警原因分布')
        .fontSize(10)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.themePal().ink3)
        .width('100%')
      Canvas(this.causeCtx)
        .width('100%')
        .height(150)
        .onReady(() => {
          this.r4 = true;
          this.drawCausePie();
        })
    }
    .width('100%')
    .padding(14)
    .backgroundColor(this.themePal().card)
    .borderRadius(16)
    .border({ width: 1, color: this.themePal().line })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  durCard() {
    Column({ space: 8 }) {
      this.sectionTitle('工单处置全局时效', '全局整体时效 · 非个人绩效')

      Text('各楼栋工单平均处置时长对比（分钟）')
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.themePal().ink3)
        .width('100%')
      Column() {
        Row({ space: 6 }) {
          this.metricCell('平均认领时长', this.mAvgClaimText(), 'blue')
          this.metricCell('平均闭环时长', this.mAvgCloseText(), 'mint')
          this.metricCell('整体超时率', this.mTimeoutRate(), 'red')
        }
        .width('100%')
      }
      .width('100%')
      .padding(9)
      .backgroundColor(this.themePal().soft)
      .borderRadius(10)

      Column() {
        Canvas(this.durCtx)
          .width('100%')
          .height(250)
          .onReady(() => {
            this.r5 = true;
            this.drawDurBar(this.durCtx, this.r5, 0);
          })
      }
      .width('100%')
      .padding(9)
      .backgroundColor(this.themePal().soft)
      .borderRadius(10)

      Column() {
        Canvas(this.durCtx2)
          .width('100%')
          .height(250)
          .onReady(() => {
            this.r8 = true;
            this.drawDurBar(this.durCtx2, this.r8, 3);
          })
      }
      .width('100%')
      .padding(9)
      .backgroundColor(this.themePal().soft)
      .borderRadius(10)
    }
    .width('100%')
    .padding(14)
    .backgroundColor(this.themePal().card)
    .borderRadius(16)
    .border({ width: 1, color: this.themePal().line })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  deviceCard() {
    Column({ space: 8 }) {
      this.sectionTitle('设备健康全局分析', '测点维度')

      Row({ space: 6 }) {
        this.metricCell('在线率', this.mOnlineRate(), 'mint')
        this.metricCell('离线设备', `${this.offlineCount()}`, 'faint')
        this.metricCell('电量异常', `${this.lowBatteryCount()}`, 'amber')
      }
      .width('100%')

      Text('在线率排行（最差在前，重点运维）')
        .fontSize(10)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.themePal().ink3)
        .width('100%')
      ForEach(this.onlineRank(), (m: Measurement) => {
        Row() {
          Text(displayNameOf(m.pointId, m.type, m.source))
            .fontSize(10)
            .fontColor(this.themePal().ink)
            .layoutWeight(1)
          Text(m.source === 'device' ? '在线' : (m.battery < 20 ? '电量异常' : (m.online ? '在线' : '离线')))
            .fontSize(8)
            .fontColor(m.source === 'device' || (m.online && m.battery >= 20) ? this.themePal().mint : Color.White)
            .backgroundColor(m.source === 'device' || (m.online && m.battery >= 20)
              ? this.themePal().mintSoft : (m.online ? this.themePal().amber : this.themePal().faint))
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
            .borderRadius(5)
          Text(m.source === 'device' ? '外接供电' : `电量 ${Math.round(m.battery)}%`)
            .fontSize(9)
            .fontColor(this.themePal().muted)
            .margin({ left: 8 })
        }
        .width('100%')
        .padding(6)
        .backgroundColor(this.themePal().soft)
        .borderRadius(7)
      }, (m: Measurement) => `dev_${m.pointId}_${m.online}_${Math.round(m.battery)}_${m.source}`)

      if (this.focusDevices().length > 0) {
        Text(`高频离线 / 电量异常测点 ${this.focusDevices().length} 台，已标记重点运维`)
          .fontSize(9)
          .fontColor(this.themePal().orange)
          .backgroundColor(this.themePal().orangeSoft)
          .width('100%')
          .padding(8)
          .borderRadius(8)
      }
    }
    .width('100%')
    .padding(14)
    .backgroundColor(this.themePal().card)
    .borderRadius(16)
    .border({ width: 1, color: this.themePal().line })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  patrolCard() {
    Column({ space: 8 }) {
      this.sectionTitle('巡检任务全局统计', '')
      Row({ space: 6 }) {
        this.metricCell('任务总数', `${this.patrolStat()[0]}`, 'blue')
        this.metricCell('已完成', `${this.patrolStat()[1]}`, 'mint')
        this.metricCell('未完成', `${this.patrolStat()[2]}`, 'amber')
        this.metricCell('发现隐患', `${this.patrolStat()[3]}`, 'red')
      }
      .width('100%')
    }
    .width('100%')
    .padding(14)
    .backgroundColor(this.themePal().card)
    .borderRadius(16)
    .border({ width: 1, color: this.themePal().line })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  ledChip(label: string, value: string, key: string) {
    Row({ space: 3 }) {
      Text(label)
        .fontSize(9)
        .fontColor(this.themePal().muted)
      Text(value === '全部' ? '不限' : value)
        .fontSize(9)
        .fontColor(value === '全部' ? this.themePal().muted : this.themePal().ink)
      Text(this.ledExpanded === key ? '▴' : '▾')
        .fontSize(7)
        .fontColor(this.themePal().faint)
    }
    .padding({ left: 9, right: 9, top: 5, bottom: 5 })
    .backgroundColor(this.ledExpanded === key ? this.themePal().blueSoft : this.themePal().soft)
    .borderRadius(13)
    .border({ width: 1, color: this.ledExpanded === key ? this.themePal().blue : this.themePal().line })
    .onClick(() => {
      this.ledExpanded = this.ledExpanded === key ? '' : key;
    })
  }

  @Builder
  ledOptions(key: string, options: string[]) {
    Row({ space: 6 }) {
      ForEach(options, (o: string) => {
        Text(o)
          .fontSize(9)
          .fontColor(this.ledValue(key) === o ? Color.White : this.themePal().ink3)
          .backgroundColor(this.ledValue(key) === o ? this.themePal().blue : this.themePal().soft)
          .padding({ left: 9, right: 9, top: 4, bottom: 4 })
          .borderRadius(11)
          .onClick(() => {
            if (key === 'ledType') {
              this.ledType = o;
            } else {
              this.ledResult = o;
            }
            this.ledExpanded = '';
          })
      }, (o: string) => `${key}_${o}_${this.ledValue(key) === o}`)
    }
    .width('100%')
  }

  private ledValue(key: string): string {
    return key === 'ledType' ? this.ledType : this.ledResult;
  }

  @Builder
  ledgerCard() {
    Column({ space: 8 }) {
      this.sectionTitle('归档台账', '全局逐条检索 · 含误报归档')

      Row({ space: 6 }) {
        this.ledChip('类型', this.ledType, 'ledType')
        this.ledChip('结果', this.ledResult, 'result')
        Text(`共 ${this.ledger().length} 条`)
          .fontSize(9)
          .fontColor(this.themePal().muted)
          .margin({ left: 2 })
      }
      .width('100%')

      if (this.ledExpanded === 'ledType') {
        this.ledOptions('ledType', ['全部', '倾角', '裂缝', '加速度', '温湿度'])
      }
      if (this.ledExpanded === 'result') {
        this.ledOptions('result', ['全部', '已闭环', '误报归档'])
      }

      Text('全局归档记录 · 可按类型与结果筛选')
        .fontSize(8)
        .fontColor(this.themePal().faint)
        .width('100%')

      if (this.ledger().length === 0) {
        Text('暂无符合条件的归档记录')
          .fontSize(10)
          .fontColor(this.themePal().faint)
          .width('100%')
          .textAlign(TextAlign.Center)
          .padding(14)
      } else {
        ForEach(this.ledShowAll ? this.ledger() : this.ledger().slice(0, 10),
          (o: WorkOrder) => {
            Column({ space: 3 }) {
              Row({ space: 6 }) {
                Text(displayNameOf(o.pointId, o.type, o.source))
                  .fontSize(10)
                  .fontColor(this.themePal().ink)
                Text(typeName(o.type))
                  .fontSize(8)
                  .fontColor(this.themePal().blue)
                  .backgroundColor(this.themePal().blueSoft)
                  .padding({ left: 5, right: 5, top: 2, bottom: 2 })
                  .borderRadius(4)
                Text(levelName(o.level))
                  .fontSize(8)
                  .fontColor(o.level >= 3 ? this.themePal().red : (o.level === 2 ? this.themePal().orange : this.themePal().amber))
                  .backgroundColor(o.level >= 3 ? this.themePal().redSoft : (o.level === 2 ? this.themePal().orangeSoft : this.themePal().amberSoft))
                  .padding({ left: 5, right: 5, top: 2, bottom: 2 })
                  .borderRadius(4)
                Text(o.status === 'false_alarm' ? '误报归档' : '已闭环')
                  .fontSize(8)
                  .fontColor(o.status === 'false_alarm' ? this.themePal().purple : this.themePal().mint)
                  .backgroundColor(o.status === 'false_alarm' ? this.themePal().purpleSoft : this.themePal().mintSoft)
                  .padding({ left: 5, right: 5, top: 2, bottom: 2 })
                  .borderRadius(4)
                Blank()
                Text(this.fmtLedTs(this.ledTs(o)))
                  .fontSize(8)
                  .fontColor(this.themePal().faint)
              }
              .width('100%')

              Text(o.conclusion.length > 0 ? `处置结论：${o.conclusion}` : statusName(o.status))
                .fontSize(9)
                .fontColor(this.themePal().muted)
                .width('100%')
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })

              if (o.result.length > 0) {
                Text(`复验：${o.result}`)
                  .fontSize(8)
                  .fontColor(this.themePal().faint)
                  .width('100%')
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
            }
            .width('100%')
            .padding(9)
            .backgroundColor(this.themePal().soft)
            .borderRadius(9)
            .alignItems(HorizontalAlign.Start)
          }, (o: WorkOrder) => `led_${o.id}_${o.status}_${o.archivedTs}`)
      }

      if (this.ledger().length > 10) {
        Text(this.ledShowAll ? '收起' : `展开全部 ${this.ledger().length} 条`)
          .fontSize(10)
          .fontColor(this.themePal().blue)
          .width('100%')
          .textAlign(TextAlign.Center)
          .padding({ top: 4, bottom: 4 })
          .onClick(() => {
            this.ledShowAll = !this.ledShowAll;
          })
      }
    }
    .width('100%')
    .padding(14)
    .backgroundColor(this.themePal().card)
    .borderRadius(16)
    .border({ width: 1, color: this.themePal().line })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  exportCard() {
    Column({ space: 8 }) {
      this.sectionTitle('报告导出', '主管专属')

      if (userService.isSupervisor()) {
        Button('导出综合分析报告（含全部指标/图表解读）')
          .width('100%')
          .height(38)
          .fontSize(11)
          .fontColor(Color.White)
          .backgroundColor(this.themePal().blue)
          .borderRadius(10)
          .onClick(() => {
            this.exportReport('report');
          })
        Button('导出原始统计数据表（Excel）')
          .width('100%')
          .height(38)
          .fontSize(11)
          .fontColor(Color.White)
          .backgroundColor(this.themePal().mint)
          .borderRadius(10)
          .onClick(() => {
            this.exportReport('csv');
          })
        Text('演示版导出为文本/CSV，正式版转换为 PDF 与 Excel 版式')
          .fontSize(8)
          .fontColor(this.themePal().faint)
          .width('100%')
      } else {
        Text('当前账号为一线，全局统计只读；报告导出权限仅主管可用')
          .fontSize(10)
          .fontColor(this.themePal().muted)
          .width('100%')
          .textAlign(TextAlign.Center)
          .padding(12)
      }
    }
    .width('100%')
    .padding(14)
    .backgroundColor(this.themePal().card)
    .borderRadius(16)
    .border({ width: 1, color: this.themePal().line })
    .alignItems(HorizontalAlign.Start)
  }

  private detailTitle(): string {
    if (this.detailKey === 'overview') {
      return '全局总览';
    }
    if (this.detailKey === 'trend') {
      return '预警与告警趋势';
    }
    if (this.detailKey === 'distribution') {
      return '告警分布分析';
    }
    if (this.detailKey === 'orders') {
      return '工单处置时效';
    }
    if (this.detailKey === 'devices') {
      return '设备健康分析';
    }
    if (this.detailKey === 'patrol') {
      return '巡检任务统计';
    }
    if (this.detailKey === 'ledger') {
      return '归档台账';
    }
    return '报告导出';
  }

  @Builder
  analysisTask(title: string, summary: string, value: string, detailKey: string, color: string) {
    Row({ space: 10 }) {
      Column() {}
        .width(4)
        .height(38)
        .borderRadius(2)
        .backgroundColor(color)

      Column({ space: 4 }) {
        Row() {
          Text(title)
            .fontSize(12)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.themePal().ink)
          Blank()
          Text(value)
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(color)
        }
        .width('100%')

        Row() {
          Text(summary)
            .fontSize(9)
            .fontColor(this.themePal().muted)
            .layoutWeight(1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text('查看详情  ›')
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
    .padding({ left: 12, right: 12, top: 10, bottom: 10 })
    .backgroundColor(this.themePal().card)
    .borderRadius(12)
    .border({ width: 1, color: this.themePal().line })
    .onClick(() => {
      this.detailKey = detailKey;
    })
  }

  @Builder
  detailContent() {
    if (this.detailKey === 'overview') {
      this.overviewCard()
    } else if (this.detailKey === 'trend') {
      this.trendCard()
    } else if (this.detailKey === 'distribution') {
      this.distCard()
    } else if (this.detailKey === 'orders') {
      this.durCard()
    } else if (this.detailKey === 'devices') {
      this.deviceCard()
    } else if (this.detailKey === 'patrol') {
      this.patrolCard()
    } else if (this.detailKey === 'ledger') {
      this.ledgerCard()
    } else {
      this.exportCard()
    }
  }

  build() {
    Column() {
      if (this.detailKey.length > 0) {
        Row({ space: 12 }) {
          Text('‹ 返回')
            .fontSize(12)
            .fontColor(this.themePal().blue)
            .onClick(() => {
              this.detailKey = '';
            })
          Text(this.detailTitle())
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.themePal().ink)
          Blank()
        }
        .width('100%')
        .height(52)
        .padding({ left: 16, right: 16 })
        .backgroundColor(this.themePal().card)
      } else {
        PhotoPageHeader({
          title: '统计分析',
          subtitle: '全局数据 · 风险 / 处置 / 设备 / 巡检',
          kind: 'campus2',
          badge: '全局概览',
          themeVersion: this.themeVersion
        })
      }

      Scroll() {
        Column({ space: 10 }) {
          if (this.detailKey.length > 0) {
            this.detailContent()
          } else {
            this.analysisTask('全局数据总览', '预警、告警、工单和设备关键指标', `${this.mTotalWarn()} 次`, 'overview', this.themePal().blue)
            this.analysisTask('预警与告警趋势', this.trendInsight('按日'), '日 / 周 / 月', 'trend', this.themePal().orange)
            this.analysisTask('告警分布分析', '按建筑、传感器类型和告警原因查看分布', `${this.mHistoryAlarmCount()} 次历史告警`, 'distribution', this.themePal().purple)
            this.analysisTask('工单处置时效', `已闭环 ${this.mClosed()} 单 · 平均闭环 ${this.mAvgCloseText()}`, `${this.mTimeout()} 超时`, 'orders', this.themePal().red)
            this.analysisTask('设备健康分析', `离线 ${this.offlineCount()} 台 · 电量异常 ${this.lowBatteryCount()} 台`, this.mOnlineRate(), 'devices', this.themePal().mint)
            this.analysisTask('巡检任务统计', `已完成 ${this.patrolStat()[1]} · 未完成 ${this.patrolStat()[2]}`, `${this.patrolStat()[0]} 项`, 'patrol', this.themePal().blue)
            this.analysisTask('归档台账', '已闭环与误报归档记录，可筛选查看', `${this.ledger().length} 条`, 'ledger', this.themePal().orange)
            this.analysisTask('报告导出', userService.isSupervisor() ? '导出综合分析报告或原始统计数据' : '查看统计报告导出权限', userService.isSupervisor() ? '可导出' : '只读', 'export', this.themePal().purple)

            Text('本页仅全局维度统计，不含个人工作量；个人处理记录见「我的」页')
              .fontSize(8)
              .fontColor(this.themePal().faint)
              .width('100%')
              .textAlign(TextAlign.Center)
              .padding({ bottom: 20 })
          }
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 8 })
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
