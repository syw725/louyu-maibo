/**
 * 测点详情 —— 文档 Tab1 板块D
 *
 * 基础信息（含 GPS 导航）/ 实时趋势 / 档案（备注+基准照片）/ 历史告警 /
 * 巡检记录 / 临时屏蔽（仅主管）/ 生成待办工单。
 *
 * 归属：C
 */

import {
  Measurement, MeasurementQuery, buildingName, displayNameOf, displayPointId
} from '../data/IMeasurementRepo';
import { RepoFactory } from '../data/RepoFactory';
import { WorkOrder, orderService, typeName, levelName, statusName } from '../service/OrderService';
import { historyService, typeColor } from '../service/HistoryService';
import { settingsService } from '../service/SettingsService';
import { userService } from '../service/UserService';
import { patrolService, PatrolTask } from '../service/PatrolService';
import { pal } from '../common/Theme';
import { thresholdsOf } from '../data/IMeasurementRepo';
import { promptAction } from '@kit.ArkUI';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import {
  PointStatus, statusLabel, statusColorKey, causeTag, gpsOf, agoText, statusOf
} from '../common/PointMeta';

@Component
export struct PointView {
  @StorageProp('themeVer') @Watch('onThemeChange') tv: number = 0;
  pointId: string = '';
  onBack: () => void = () => {};
  onGoTodo: () => void = () => {};
  onOpenOrder: (id: string) => void = () => {};

  @State m: Measurement | undefined = undefined;
  @State tiltB: Measurement | undefined = undefined;
  @State orders: WorkOrder[] = [];
  @State patrols: PatrolTask[] = [];
  @State samples: number[] = [];
  @State extraPhotos: string[] = [];
  @State version: number = 0;

  private repoHandle: number = -1;
  private orderHandle: number = -1;
  private patrolHandle: number = -1;
  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private ready: boolean = false;

  private onThemeChange(): void {
    this.drawChart();
  }

  aboutToAppear(): void {
    this.repoHandle = RepoFactory.get().subscribe({} as MeasurementQuery, (list: Measurement[]) => {
      this.tiltB = undefined;
      for (let i = 0; i < list.length; i++) {
        if (list[i].pointId === 'JX-A-F01-W03' && list[i].source === 'device') {
          this.tiltB = list[i];
        }
        if (list[i].pointId === this.pointId) {
          this.m = list[i];
          this.samples = historyService.get(this.pointId);
          this.version++;
          this.drawChart();
        }
      }
    });
    this.orderHandle = orderService.subscribe((list: WorkOrder[]) => {
      const out: WorkOrder[] = [];
      for (let i = 0; i < list.length; i++) {
        if (list[i].pointId === this.pointId) {
          out.push(list[i]);
        }
      }
      this.orders = out;
      this.version++;
    });
    this.patrolHandle = patrolService.subscribe((list: PatrolTask[]) => {
      this.patrols = patrolService.byPoint(this.pointId);
      this.version++;
    });
  }

  aboutToDisappear(): void {
    RepoFactory.get().unsubscribe(this.repoHandle);
    orderService.unsubscribe(this.orderHandle);
    patrolService.unsubscribe(this.patrolHandle);
  }

  private th(): number[] {
    if (this.m === undefined) {
      return thresholdsOf('tilt');
    }
    return settingsService.thresholdsFor(this.m.type);
  }

  private status(): PointStatus {
    if (this.m === undefined) {
      return 'normal';
    }
    return statusOf(this.m, settingsService.thresholdsFor(this.m.type));
  }

  private colorOf(key: string): string {
    const p = pal();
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

  private fmtFull(ts: number): string {
    const d: Date = new Date(ts);
    const two = (n: number): string => n < 10 ? `0${n}` : `${n}`;
    return `${d.getMonth() + 1}-${two(d.getDate())} ${two(d.getHours())}:${two(d.getMinutes())}`;
  }

  private shieldLeft(): number {
    if (this.m === undefined) {
      return 0;
    }
    const until: number = settingsService.shieldUntil(this.pointId);
    return until > Date.now() ? Math.round((until - Date.now()) / 60000) : 0;
  }

  /** 近 24 小时内该测点的告警（用于时间轴打点） */
  private orders24h(): WorkOrder[] {
    const since: number = Date.now() - 24 * 3600000;
    const out: WorkOrder[] = [];
    for (let i = 0; i < this.orders.length; i++) {
      if (this.orders[i].firstTs >= since) {
        out.push(this.orders[i]);
      }
    }
    return out;
  }

  /** 告警点在 24h 时间轴上的水平位置（%） */
  private alarmX(o: WorkOrder): number {
    const span: number = 24 * 3600000;
    const frac: number = (Date.now() - o.firstTs) / span;
    const pct: number = (1 - frac) * 96;
    return pct < 1 ? 1 : pct;
  }

  // ---------------- 趋势图 ----------------

  private drawChart(): void {
    if (!this.ready || this.m === undefined) {
      return;
    }
    const ctx: CanvasRenderingContext2D = this.ctx;
    const w: number = ctx.width;
    const h: number = ctx.height;
    ctx.clearRect(0, 0, w, h);
    const data: number[] = this.samples;
    if (data.length < 2) {
      return;
    }
    const t: number[] = settingsService.thresholdsFor(this.m.type);
    let dataMax: number = 0;
    for (let i = 0; i < data.length; i++) {
      if (data[i] > dataMax) {
        dataMax = data[i];
      }
    }
    const maxV: number = Math.max(dataMax * 1.15, t[2] * 1.2);
    const padL: number = 4;
    const padR: number = 30;
    const padT: number = 10;
    const padB: number = 10;
    const plotW: number = w - padL - padR;
    const plotH: number = h - padT - padB;
    const step: number = plotW / (data.length - 1);
    const yOf = (v: number): number => padT + plotH * (1 - v / maxV);

    // 阈值带
    const edges: number[] = [0, t[0], t[1], t[2], maxV];
    const bandColors: string[] = [pal().mint, pal().amber, pal().orange, pal().red];
    for (let k = 0; k < 4; k++) {
      const yTop: number = yOf(edges[k + 1]);
      const yBottom: number = yOf(edges[k]);
      ctx.globalAlpha = 0.09;
      ctx.fillStyle = bandColors[k];
      ctx.fillRect(padL, yTop, plotW, yBottom - yTop);
      ctx.globalAlpha = 1;
    }

    // 阈值虚线 + 右侧刻度
    ctx.setLineDash([4, 4]);
    ctx.lineWidth = 1;
    ctx.font = '9px sans-serif';
    ctx.textAlign = 'right';
    for (let k = 0; k < 3; k++) {
      if (t[k] < maxV) {
        const y: number = yOf(t[k]);
        ctx.beginPath();
        ctx.strokeStyle = bandColors[k + 1];
        ctx.moveTo(padL, y);
        ctx.lineTo(padL + plotW, y);
        ctx.stroke();
        ctx.fillStyle = bandColors[k + 1];
        ctx.fillText(`${t[k]}`, w - 2, y + 3);
      }
    }
    ctx.setLineDash([]);

    // 面积 + 折线
    const lineColor: string = this.m.type === 'tilt' ? pal().blue : (this.m.type === 'crack' ? pal().mint : pal().purple);
    ctx.beginPath();
    ctx.moveTo(padL, h - padB);
    for (let i = 0; i < data.length; i++) {
      ctx.lineTo(padL + step * i, yOf(data[i]));
    }
    ctx.lineTo(padL + plotW, h - padB);
    ctx.closePath();
    ctx.globalAlpha = 0.12;
    ctx.fillStyle = lineColor;
    ctx.fill();
    ctx.globalAlpha = 1;

    ctx.beginPath();
    for (let i = 0; i < data.length; i++) {
      const x: number = padL + step * i;
      const y: number = yOf(data[i]);
      if (i === 0) {
        ctx.moveTo(x, y);
      } else {
        ctx.lineTo(x, y);
      }
    }
    ctx.strokeStyle = lineColor;
    ctx.lineWidth = 2;
    ctx.stroke();

    // 最新点（越限时红色标注历史告警点位）
    const lastX: number = padL + step * (data.length - 1);
    const lastY: number = yOf(data[data.length - 1]);
    const st: PointStatus = this.status();
    const dotColor: string = st === 'urgent' || st === 'alarm' ? pal().red : lineColor;
    ctx.beginPath();
    ctx.arc(lastX, lastY, 4, 0, Math.PI * 2);
    ctx.fillStyle = dotColor;
    ctx.fill();
    ctx.lineWidth = 2;
    ctx.strokeStyle = pal().card;
    ctx.stroke();
  }

  // ---------------- 操作 ----------------

  private shieldFor(hours: number): void {
    if (!userService.isSupervisor()) {
      return;
    }
    const me = userService.me();
    settingsService.shield(this.pointId, hours, me === undefined ? '' : me.name);
    this.version++;
    promptAction.showToast({ message: `已临时屏蔽 ${hours} 小时，到期自动恢复，操作已写入审计日志` });
  }

  private createOrder(): void {
    if (this.m === undefined) {
      return;
    }
    const me = userService.me();
    const o: WorkOrder = orderService.createManual(this.m, me === undefined ? '' : me.name, '');
    promptAction.showToast({ message: `已生成待办工单 ${o.id}` });
    this.onGoTodo();
  }

  private async pickPhoto(): Promise<void> {
    const picker = new photoAccessHelper.PhotoViewPicker();
    const opt: photoAccessHelper.PhotoSelectOptions = {
      maxSelectNumber: 2,
      isPhotoTakingSupported: false
    };
    const res: photoAccessHelper.PhotoSelectResult = await picker.select(opt);
    for (let i = 0; i < res.photoUris.length; i++) {
      this.extraPhotos.push(res.photoUris[i]);
    }
    if (res.photoUris.length > 0) {
      promptAction.showToast({ message: '已上传，照片自动附加点位/时间/操作人水印' });
    }
  }

  // ---------------- UI 片段 ----------------

  @Builder
  infoCell(label: string, value: string) {
    Row() {
      Text(label)
        .fontSize(10)
        .fontColor(pal().muted)
        .width(76)
      Text(value)
        .fontSize(11)
        .fontColor(pal().text)
        .layoutWeight(1)
    }
    .width('100%')
    .padding({ top: 5, bottom: 5 })
  }

  @Builder
  sectionTitle(title: string, note: string) {
    Row() {
      Text(title)
        .fontSize(13)
        .fontWeight(FontWeight.Bold)
        .fontColor(pal().ink)
      Blank()
      Text(note)
        .fontSize(9)
        .fontColor(pal().faint)
    }
    .width('100%')
  }

  @Builder
  baseCard() {
    Column({ space: 6 }) {
      this.sectionTitle('测点基础信息', this.m === undefined ? '' : typeName(this.m.type))
      if (this.m !== undefined) {
        this.infoCell('测点名称', displayNameOf(this.m.pointId, this.m.type, this.m.source))
      }
      if (this.m !== undefined && this.m.source === 'device' &&
        this.m.pointId === 'JX-A-F01-W01') {
        this.infoCell('外接倾角B', this.tiltB === undefined ? '倾角B —— 未接入' :
          `${displayNameOf(this.tiltB.pointId, this.tiltB.type, this.tiltB.source)} · ${
            this.tiltB.value === null ? '--' : `${this.tiltB.value} ${this.tiltB.unit}`}`)
      }
      if (this.m !== undefined && this.m.source === 'device' && this.m.type === 'crack') {
        this.infoCell('测量范围', '0~10 mm')
      }
      if (this.m !== undefined && this.m.source === 'device' &&
        this.m.type === 'temp' && this.m.humidity !== undefined) {
        this.infoCell('环境湿度', `${this.m.humidity} %RH`)
      }
      this.infoCell('测点编号', displayPointId(this.pointId))
      this.infoCell('安装位置', this.m === undefined ? '--' : `${buildingName(this.m.buildingId)} ${this.m.floor}F`)
      this.infoCell('告警阈值', this.m !== undefined && this.m.source === 'device' &&
        this.m.type === 'vibration'
        ? '仅展示趋势，不参与分级'
        : (this.m !== undefined && this.m.source === 'device' && this.m.type === 'crack'
          ? `预警/紧急 ${this.th()[0]} / ${this.th()[1]}`
          : `关注/预警/紧急 ${this.th().join(' / ')}`))
      this.infoCell(this.m !== undefined && this.m.source === 'device' ? '供电方式' : '设备电量',
        this.m !== undefined && this.m.source === 'device'
          ? '外接供电' : (this.m === undefined ? '--' : `${Math.round(this.m.battery)}%`))
      this.infoCell('通信状态', this.m === undefined ? '--' : (this.m.online ? '在线' : '离线'))

      Row() {
        Text('GPS 定位')
          .fontSize(10)
          .fontColor(pal().muted)
          .width(76)
        Text(this.m === undefined ? '--' :
          `${gpsOf(this.m.buildingId).lat.toFixed(4)}, ${gpsOf(this.m.buildingId).lng.toFixed(4)}`)
          .fontSize(11)
          .fontColor(pal().text)
          .layoutWeight(1)
        Text('导航 ›')
          .fontSize(10)
          .fontColor(pal().blue)
          .onClick(() => {
            promptAction.showToast({ message: '已唤起地图导航（演示环境）' });
          })
      }
      .width('100%')
      .padding({ top: 5, bottom: 5 })
    }
    .width('100%')
    .padding(14)
    .backgroundColor(pal().card)
    .borderRadius(14)
    .border({ width: 1, color: pal().line })
  }

  @Builder
  trendCard() {
    Column({ space: 8 }) {
      this.sectionTitle('实时趋势', `最近 ${this.samples.length} 个采样 · 临近阈值自动预警`)

      Row() {
        Text(this.m === undefined || this.m.value === null ? '--' : `${this.m.value}`)
          .fontSize(26)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.colorOf(statusColorKey(this.status(), this.m === undefined ? undefined : this.m.type)))
        Text(this.m === undefined ? '' : ` ${this.m.unit}`)
          .fontSize(11)
          .fontColor(pal().muted)
        Blank()
        Text(statusLabel(this.status(), this.m === undefined ? undefined : this.m.type))
          .fontSize(9)
          .fontColor(this.status() === 'normal' || this.status() === 'near' ?
            this.colorOf(statusColorKey(this.status(), this.m === undefined ? undefined : this.m.type)) : Color.White)
          .backgroundColor(this.colorOf(statusColorKey(this.status(), this.m === undefined ? undefined : this.m.type)))
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .borderRadius(6)
      }
      .width('100%')

      Canvas(this.ctx)
        .width('100%')
        .height(140)
        .onReady(() => {
          this.ready = true;
          this.drawChart();
        })

      if (this.status() === 'near') {
        Text('⚠ 已达注意阈值 80%，临近越限，请加密观测')
          .fontSize(9)
          .fontColor(pal().amber)
          .backgroundColor(pal().amberSoft)
          .width('100%')
          .padding(8)
          .borderRadius(8)
      }

      // 曲线标注历史告警点：近 24 小时告警时间轴
      Column({ space: 4 }) {
        Row() {
          Text('历史告警点（近 24 小时）')
            .fontSize(9)
            .fontColor(pal().muted)
          Blank()
          Text(`${this.orders24h().length} 次`)
            .fontSize(9)
            .fontColor(pal().faint)
        }
        .width('100%')

        Stack({ alignContent: Alignment.TopStart }) {
          Column()
            .width('100%')
            .height(10)
            .backgroundColor(pal().soft)
            .borderRadius(5)
          ForEach(this.orders24h(), (o: WorkOrder) => {
            Column()
              .width(8)
              .height(8)
              .borderRadius(4)
              .backgroundColor(o.level >= 3 ? pal().red : (o.level === 2 ? pal().orange : pal().amber))
              .position({ x: `${this.alarmX(o)}%`, y: 1 })
          }, (o: WorkOrder) => `tl_${o.id}_${o.level}`)
        }
        .width('100%')
        .height(10)

        Row() {
          Text('24h 前')
            .fontSize(8)
            .fontColor(pal().faint)
          Blank()
          Text('现在')
            .fontSize(8)
            .fontColor(pal().faint)
        }
        .width('100%')
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .padding(14)
    .backgroundColor(pal().card)
    .borderRadius(14)
    .border({ width: 1, color: pal().line })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  archiveCard() {
    Column({ space: 8 }) {
      this.sectionTitle('档案', userService.isSupervisor() ? '主管/巡检负责人可上传' : '全员查看')
      Text('运维备注：基础沉降观测点每季度复核一次；本测点 2026-09 完成基准值标定，基准读数 0.16 deg。')
        .fontSize(10)
        .fontColor(pal().ink3)
        .width('100%')

      Row({ space: 8 }) {
        Image($r('app.media.bg_teaching'))
          .width(72)
          .height(54)
          .borderRadius(8)
          .objectFit(ImageFit.Cover)
        Image($r('app.media.bg_library'))
          .width(72)
          .height(54)
          .borderRadius(8)
          .objectFit(ImageFit.Cover)
        ForEach(this.extraPhotos, (u: string) => {
          Image(u)
            .width(72)
            .height(54)
            .borderRadius(8)
            .objectFit(ImageFit.Cover)
        }, (u: string) => u)

        if (userService.isSupervisor()) {
          Column({ space: 2 }) {
            Text('＋')
              .fontSize(16)
              .fontColor(pal().blue)
            Text('上传')
              .fontSize(8)
              .fontColor(pal().blue)
          }
          .width(54)
          .height(54)
          .justifyContent(FlexAlign.Center)
          .backgroundColor(pal().blueSoft)
          .borderRadius(8)
          .onClick(() => {
            this.pickPhoto().catch(() => {});
          })
        }
      }
      .width('100%')

      Text('基准对比照片：左为标定基准，右为最近巡检留档')
        .fontSize(8)
        .fontColor(pal().faint)
        .width('100%')
    }
    .width('100%')
    .padding(14)
    .backgroundColor(pal().card)
    .borderRadius(14)
    .border({ width: 1, color: pal().line })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  historyCard() {
    Column({ space: 8 }) {
      this.sectionTitle('历史告警记录', `${this.orders.length} 条`)
      if (this.orders.length === 0) {
        Text('暂无告警记录')
          .fontSize(10)
          .fontColor(pal().faint)
          .width('100%')
          .textAlign(TextAlign.Center)
          .padding(10)
      }
      ForEach(this.orders, (o: WorkOrder) => {
        Row({ space: 8 }) {
          Text(levelName(o.level))
            .fontSize(8)
            .fontColor(o.level >= 3 ? Color.White : pal().ink3)
            .backgroundColor(o.level >= 3 ? pal().red : (o.level === 2 ? pal().orange : pal().amber))
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
            .borderRadius(5)
          Column({ space: 1 }) {
            Text(`${typeName(o.type)} ${o.value}${o.unit}`)
              .fontSize(10)
              .fontColor(pal().ink)
            Text(`${this.fmtFull(o.firstTs)} · ${statusName(o.status)}`)
              .fontSize(8)
              .fontColor(pal().muted)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          Text('详情 ›')
            .fontSize(9)
            .fontColor(pal().blue)
        }
        .width('100%')
        .padding(8)
        .backgroundColor(pal().soft)
        .borderRadius(8)
        .onClick(() => {
          this.onOpenOrder(o.id);
        })
      }, (o: WorkOrder) => `${o.id}_${o.status}_${o.level}`)
    }
    .width('100%')
    .padding(14)
    .backgroundColor(pal().card)
    .borderRadius(14)
    .border({ width: 1, color: pal().line })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  patrolCard() {
    Column({ space: 8 }) {
      this.sectionTitle('巡检记录', '绑定测点 · 可溯源')
      if (this.patrols.length === 0) {
        Text('暂无巡检记录')
          .fontSize(10)
          .fontColor(pal().faint)
          .width('100%')
          .textAlign(TextAlign.Center)
          .padding(10)
      }
      ForEach(this.patrols, (t: PatrolTask) => {
        Column({ space: 2 }) {
          Text(`${t.kind} · ${t.assignee} · ${t.status}`)
            .fontSize(10)
            .fontColor(pal().ink)
            .width('100%')
          if (t.status === '已完成') {
            Text(`${this.fmtFull(t.doneTs)}：${t.record}`)
              .fontSize(9)
              .fontColor(pal().muted)
              .width('100%')
          } else {
            Text(`截止 ${this.fmtFull(t.dueTs)} 前完成`)
              .fontSize(9)
              .fontColor(pal().amber)
              .width('100%')
          }
        }
        .width('100%')
        .padding(8)
        .backgroundColor(pal().soft)
        .borderRadius(8)
      }, (t: PatrolTask) => `${t.id}_${t.status}`)
    }
    .width('100%')
    .padding(14)
    .backgroundColor(pal().card)
    .borderRadius(14)
    .border({ width: 1, color: pal().line })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  shieldCard() {
    Column({ space: 8 }) {
      this.sectionTitle('告警屏蔽', '仅主管可见 · 操作写审计')
      if (this.shieldLeft() > 0) {
        Row() {
          Text(`告警屏蔽中，剩余 ${this.shieldLeft()} 分钟，到期自动恢复`)
            .fontSize(10)
            .fontColor(pal().orange)
            .layoutWeight(1)
          Text('提前解除')
            .fontSize(9)
            .fontColor(pal().blue)
            .onClick(() => {
              const me = userService.me();
              settingsService.unshield(this.pointId, me === undefined ? '' : me.name);
              this.version++;
              promptAction.showToast({ message: '已解除屏蔽' });
            })
        }
        .width('100%')
        .padding(8)
        .backgroundColor(pal().orangeSoft)
        .borderRadius(8)
      } else {
        Row({ space: 8 }) {
          Text('临时屏蔽本测点告警')
            .fontSize(10)
            .fontColor(pal().muted)
            .layoutWeight(1)
          Text('1h')
            .fontSize(9)
            .fontColor(pal().blue)
            .backgroundColor(pal().blueSoft)
            .padding({ left: 8, right: 8, top: 3, bottom: 3 })
            .borderRadius(6)
            .onClick(() => {
              this.shieldFor(1);
            })
          Text('4h')
            .fontSize(9)
            .fontColor(pal().blue)
            .backgroundColor(pal().blueSoft)
            .padding({ left: 8, right: 8, top: 3, bottom: 3 })
            .borderRadius(6)
            .onClick(() => {
              this.shieldFor(4);
            })
          Text('24h')
            .fontSize(9)
            .fontColor(pal().blue)
            .backgroundColor(pal().blueSoft)
            .padding({ left: 8, right: 8, top: 3, bottom: 3 })
            .borderRadius(6)
            .onClick(() => {
              this.shieldFor(24);
            })
        }
        .width('100%')
        .padding(8)
        .backgroundColor(pal().soft)
        .borderRadius(8)
      }
    }
    .width('100%')
    .padding(14)
    .backgroundColor(pal().card)
    .borderRadius(14)
    .border({ width: 1, color: pal().line })
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Column() {
      Row({ space: 10 }) {
        Text('‹ 返回')
          .fontSize(12)
          .fontColor(pal().blue)
          .onClick(() => {
            this.onBack();
          })
        Text(this.m === undefined ? this.pointId :
          displayNameOf(this.m.pointId, this.m.type, this.m.source))
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(pal().ink)
        Blank()
        if (this.m !== undefined) {
          Text(this.m.online ? '在线' : '离线')
            .fontSize(9)
            .fontColor(this.m.online ? pal().mint : Color.White)
            .backgroundColor(this.m.online ? pal().mintSoft : pal().faint)
            .padding({ left: 8, right: 8, top: 3, bottom: 3 })
            .borderRadius(6)
        }
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: 12, bottom: 8 })

      Scroll() {
        Column({ space: 10 }) {
          this.baseCard()
          this.trendCard()
          this.archiveCard()
          this.historyCard()
          this.patrolCard()
          if (userService.isSupervisor()) {
            this.shieldCard()
          }

          Button('生成待办工单')
            .width('100%')
            .height(42)
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(Color.White)
            .backgroundColor(pal().blue)
            .borderRadius(12)
            .onClick(() => {
              this.createOrder();
            })

          Text('临近预警 / 离线恢复通知订阅可在「我的 - 消息通知设置」统一管理')
            .fontSize(8)
            .fontColor(pal().faint)
            .width('100%')
            .textAlign(TextAlign.Center)
            .padding({ bottom: 20 })
        }
        .width('100%')
        .padding({ left: 12, right: 12 })
      }
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .align(Alignment.Top)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(pal().paper)
    .opacity(this.tv >= 0 ? 1 : 1)  // 读 tv 建立 themeVer 依赖
  }
}
