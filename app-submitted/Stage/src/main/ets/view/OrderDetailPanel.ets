/**
 * 工单详情 —— 文档 Tab2 板块C
 *
 * 基础信息 / 流转日志全留痕 / 留言区 / 优先级管控（主管）/ 协同处置 /
 * 处置表单（结论选项+模板+佐证+离线暂存）/ 撤回 / 审核归档·驳回 / 快捷联系 / 应急知识库。
 *
 * 归属：C
 */

import { Measurement, MeasurementQuery, buildingName, displayNameOf, thresholdsOf } from '../data/IMeasurementRepo';
import { RepoFactory } from '../data/RepoFactory';
import { WorkOrder, orderService, typeName, levelName, statusName, priorityName } from '../service/OrderService';
import { settingsService } from '../service/SettingsService';
import { userService } from '../service/UserService';
import { patrolService } from '../service/PatrolService';
import { pal } from '../common/Theme';
import { promptAction } from '@kit.ArkUI';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { gpsOf } from '../common/PointMeta';

const CONCLUSIONS: string[] = ['隐患确认维修', '持续观测', '误报', '等待维保', '已临时加固'];

@Component
export struct OrderDetailPanel {
  @StorageProp('themeVer') tv: number = 0;
  orderId: string = '';
  onBack: () => void = () => {};
  onOpenPoint: (id: string) => void = () => {};

  @State o: WorkOrder | undefined = undefined;
  @State tiltB: Measurement | undefined = undefined;
  @State conclusion: string = '';
  @State actionText: string = '';
  @State photos: number = 0;
  @State resultText: string = '';
  @State rejectText: string = '';
  @State msgInput: string = '';
  @State showKnowledge: boolean = false;
  @State aiAnalyzed: boolean = false;
  @State ver: number = 0;

  private orderHandle: number = -1;
  private repoHandle: number = -1;

  aboutToAppear(): void {
    this.reload();
    this.orderHandle = orderService.subscribe(() => {
      this.reload();
    });
    this.repoHandle = RepoFactory.get().subscribe({} as MeasurementQuery, (list: Measurement[]) => {
      this.tiltB = undefined;
      for (let i = 0; i < list.length; i++) {
        if (list[i].pointId === 'JX-A-F01-W03' && list[i].source === 'device') {
          this.tiltB = list[i];
          break;
        }
      }
    });
  }

  aboutToDisappear(): void {
    orderService.unsubscribe(this.orderHandle);
    RepoFactory.get().unsubscribe(this.repoHandle);
  }

  private reload(): void {
    const o = orderService.getById(this.orderId);
    if (o !== undefined) {
      this.o = o;
      this.ver++;
    }
  }

  private me(): string {
    const a = userService.me();
    return a === undefined ? '' : a.name;
  }

  private isMain(): boolean {
    return this.o !== undefined && this.o.claimedBy === this.me();
  }

  private fmtFull(ts: number): string {
    if (ts === 0) {
      return '--';
    }
    const d: Date = new Date(ts);
    const two = (n: number): string => n < 10 ? `0${n}` : `${n}`;
    return `${d.getMonth() + 1}-${two(d.getDate())} ${two(d.getHours())}:${two(d.getMinutes())}`;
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
    return p.muted;
  }

  private th(): number[] {
    if (this.o === undefined) {
      return thresholdsOf('tilt');
    }
    return settingsService.thresholdsFor(this.o.type);
  }

  private analysisSummary(): string {
    if (this.o === undefined) {
      return '';
    }
    if (this.o.type === 'temp') {
      return `当前温度读数 ${this.o.value}${this.o.unit}。温度仅作环境显示，不参与结构风险分级。`;
    }
    return `当前${typeName(this.o.type)}读数 ${this.o.value}${this.o.unit}，工单等级为${levelName(this.o.level)}。`;
  }

  private analysisAdvice(): string {
    if (this.o === undefined) {
      return '';
    }
    if (this.o.type === 'tilt') {
      return this.o.level >= 3
        ? '建议立即设置现场警戒并限制人员进入，复测确认读数后联系结构专业人员评估；不要仅凭单次读数自行加固。'
        : '建议复测倾角并核对传感器安装与周边施工、车辆或风力影响，记录读数变化；若持续升高或达到更高等级，及时升级处置。';
    }
    if (this.o.type === 'crack') {
      return this.o.level >= 3
        ? '建议先设置警戒并联系结构专业人员现场评估，使用裂缝标记/量具复测并留存照片；评估前不要自行注浆或遮盖裂缝。'
        : '建议标记裂缝位置并复测宽度，记录时间与照片，排查附近施工或碰撞影响；若读数继续增长或达到紧急阈值，立即升级处置。';
    }
    if (this.o.type === 'vibration') {
      return this.o.level >= 3
        ? '建议核实振动来源并暂时限制相关设备或车辆作业，重复测量确认峰值，通知现场负责人评估后再恢复作业。'
        : '建议记录振动发生时间，排查车辆、机械和施工振源并复测；必要时错峰作业，若持续超限或达到紧急阈值则升级处置。';
    }
    return '建议现场核实环境读数与设备状态，并持续观察变化。';
  }

  private fillTemplate(): void {
    const map: Map<string, string> = new Map<string, string>([
      ['隐患确认维修', '现场核实隐患属实，已设置警戒并联系维保进场维修，维修后复测数据留档。'],
      ['持续观测', '现场核实暂无明显变化，已加密观测频次并布设观测标靶，纳入周检清单。'],
      ['误报', '现场核查未见异常，判断为偶发干扰（车辆/施工/大风），建议纳入干扰样本观察。'],
      ['等待维保', '现场已完成安全围挡与警示，维保单位已接单，预计 24 小时内到场处置。'],
      ['已临时加固', '现场已采用支撑/粘贴碳纤维等方式临时加固，结构趋于稳定，转长期观测。']
    ]);
    const t: string | undefined = map.get(this.conclusion);
    if (t !== undefined) {
      this.actionText = t;
    }
  }

  private async pickPhotos(): Promise<void> {
    const picker = new photoAccessHelper.PhotoViewPicker();
    const opt: photoAccessHelper.PhotoSelectOptions = {
      maxSelectNumber: 3,
      isPhotoTakingSupported: false
    };
    const res: photoAccessHelper.PhotoSelectResult = await picker.select(opt);
    this.photos += res.photoUris.length;
    if (res.photoUris.length > 0) {
      promptAction.showToast({ message: `已上传 ${res.photoUris.length} 张，自动附加点位/时间/操作人水印` });
    }
  }

  private submit(): void {
    if (this.o === undefined) {
      return;
    }
    if (this.conclusion.length === 0) {
      promptAction.showToast({ message: '请先选择处置结论' });
      return;
    }
    if (this.actionText.trim().length === 0) {
      promptAction.showToast({ message: '请填写处置描述（可一键填充模板）' });
      return;
    }
    orderService.submitAction(this.o.id, this.conclusion, this.actionText.trim(), this.photos, this.me());
    promptAction.showToast({ message: '已提交，等待主管审核归档；提交人可在归档前撤回' });
  }

  // ---------------- UI ----------------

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
    .padding({ top: 4, bottom: 4 })
  }

  @Builder
  baseCard() {
    Column({ space: 6 }) {
      Row({ space: 6 }) {
        Text(this.o === undefined ? '' : levelName(this.o.level))
          .fontSize(9)
          .fontColor(this.o !== undefined && this.o.level >= 3 ? Color.White : pal().ink3)
          .backgroundColor(this.o === undefined ? pal().soft : this.colorOf(this.o.level >= 3 ? 'red' : (this.o.level === 2 ? 'orange' : 'amber')))
          .padding({ left: 7, right: 7, top: 3, bottom: 3 })
          .borderRadius(6)
        Text(this.o === undefined ? '' : `工单 ${this.o.id}`)
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor(pal().ink)
        Blank()
        Text(this.o === undefined ? '' : statusName(this.o.status))
          .fontSize(9)
          .fontColor(pal().ink3)
          .backgroundColor(pal().soft)
          .padding({ left: 7, right: 7, top: 3, bottom: 3 })
          .borderRadius(6)
      }
      .width('100%')

      if (this.o !== undefined && this.o.interference) {
        Text('【疑似干扰告警】同点位短时重复告警已自动合并，不重复群发通知')
          .fontSize(9)
          .fontColor(pal().purple)
          .backgroundColor(pal().purpleSoft)
          .width('100%')
          .padding(6)
          .borderRadius(6)
      }

      this.infoCell('测点位置', this.o === undefined ? '--' :
        `${buildingName(this.o.buildingId)} ${this.o.floor}F · ${
          displayNameOf(this.o.pointId, this.o.type, this.o.source)}`)
      if (this.o !== undefined && this.o.source === 'device' &&
        this.o.pointId === 'JX-A-F01-W01') {
        this.infoCell('外接倾角B', this.tiltB === undefined ? '倾角B —— 未接入' :
          `${displayNameOf(this.tiltB.pointId, this.tiltB.type, this.tiltB.source)} · ${
            this.tiltB.value === null ? '--' : `${this.tiltB.value} ${this.tiltB.unit}`}`)
      }
      if (this.o !== undefined && this.o.source === 'device' && this.o.type === 'crack') {
        this.infoCell('裂缝量程', '0~10 mm')
      }
      this.infoCell('异常数值', this.o === undefined ? '--' :
        `${typeName(this.o.type)} ${this.o.value}${this.o.unit}（阈值 ${this.th().join('/')}）`)
      this.infoCell('设备状态', this.o === undefined ? '--' :
        (this.o.source === 'device' ? '在线 · 外接供电' : '在线 · 电量充足'))
      this.infoCell('告警来源', this.o === undefined || this.o.log.length === 0 ? '传感器自动上报' :
        (this.o.log[0].kind === '手动发起' ? '巡检手动上报' : '传感器自动上报'))
      this.infoCell('发生时间', this.o === undefined ? '--' : this.fmtFull(this.o.firstTs))
      this.infoCell('主处理人', this.o === undefined || this.o.claimedBy === '' ? '未认领' : this.o.claimedBy)

      Row() {
        Text('测点定位导航')
          .fontSize(10)
          .fontColor(pal().blue)
          .layoutWeight(1)
        if (this.o !== undefined) {
          Text(`${gpsOf(this.o.buildingId).lat.toFixed(4)}, ${gpsOf(this.o.buildingId).lng.toFixed(4)}`)
            .fontSize(9)
            .fontColor(pal().muted)
        }
        Text(' 导航 ›')
          .fontSize(10)
          .fontColor(pal().blue)
          .onClick(() => {
            this.onOpenPoint(this.o === undefined ? '' : this.o.pointId);
          })
      }
      .width('100%')
      .padding({ top: 4, bottom: 4 })
    }
    .width('100%')
    .padding(13)
    .backgroundColor(pal().card)
    .borderRadius(14)
    .border({ width: 1, color: pal().line })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  priorityCard() {
    if (userService.isSupervisor()) {
      Row({ space: 10 }) {
        Text('优先级管控')
          .fontSize(10)
          .fontColor(pal().muted)
        Text(this.o === undefined ? '' : priorityName(this.o.priority))
          .fontSize(11)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.o !== undefined && this.o.priority >= 3 ? pal().red : pal().ink)
        Text('▲ 上调')
          .fontSize(9)
          .fontColor(pal().red)
          .backgroundColor(pal().redSoft)
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .borderRadius(6)
          .onClick(() => {
            orderService.adjustPriority(this.orderId, 1, this.me());
          })
        Text('▼ 下调')
          .fontSize(9)
          .fontColor(pal().blue)
          .backgroundColor(pal().blueSoft)
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .borderRadius(6)
          .onClick(() => {
            orderService.adjustPriority(this.orderId, -1, this.me());
          })
        Blank()
        Text('写入日志')
          .fontSize(8)
          .fontColor(pal().faint)
      }
      .width('100%')
      .padding(10)
      .backgroundColor(pal().soft)
      .borderRadius(10)
    }
  }

  @Builder
  logCard() {
    Column({ space: 8 }) {
      Row() {
        Text('流转日志')
          .fontSize(12)
          .fontWeight(FontWeight.Bold)
          .fontColor(pal().ink)
        Blank()
        Text('全部操作留痕 · 考核依据')
          .fontSize(8)
          .fontColor(pal().faint)
      }
      .width('100%')

      if (this.o !== undefined) {
        ForEach(this.o.log, (e: FlowEntryView) => {
          Row({ space: 8 }) {
            Column()
              .width(6)
              .height(6)
              .borderRadius(3)
              .backgroundColor(e.kind === '超时' || e.kind === '驳回' ? pal().red : (e.kind === '审核' ? pal().mint : pal().blue))
              .margin({ top: 4 })
            Column({ space: 1 }) {
              Text(`${e.text}`)
                .fontSize(10)
                .fontColor(pal().ink3)
                .width('100%')
              Text(`${e.actor} · ${this.fmtFull(e.ts)} · ${e.kind}`)
                .fontSize(8)
                .fontColor(pal().faint)
                .width('100%')
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
          }
          .width('100%')
        }, (e: FlowEntryView) => `${e.ts}_${e.kind}_${e.text}`)
      }
    }
    .width('100%')
    .padding(13)
    .backgroundColor(pal().card)
    .borderRadius(14)
    .border({ width: 1, color: pal().line })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  messageCard() {
    Column({ space: 8 }) {
      Text('工单留言（仅沟通，不替代正式处置归档）')
        .fontSize(11)
        .fontWeight(FontWeight.Bold)
        .fontColor(pal().ink)
        .width('100%')

      if (this.o !== undefined) {
        ForEach(this.o.messages, (m: MsgView) => {
          Column({ space: 1 }) {
            Text(`${m.actor}：${m.text}`)
              .fontSize(10)
              .fontColor(pal().ink3)
              .width('100%')
            Text(this.fmtFull(m.ts))
              .fontSize(8)
              .fontColor(pal().faint)
          }
          .width('100%')
          .padding(8)
          .backgroundColor(pal().soft)
          .borderRadius(8)
          .alignItems(HorizontalAlign.Start)
        }, (m: MsgView) => `${m.ts}_${m.actor}_${m.text}`)
      }

      Row({ space: 8 }) {
        TextInput({ placeholder: '留言沟通…', text: this.msgInput })
          .fontSize(10)
          .height(32)
          .backgroundColor(pal().soft)
          .layoutWeight(1)
          .onChange((v: string) => {
            this.msgInput = v;
          })
        Text('发送')
          .fontSize(10)
          .fontColor(Color.White)
          .backgroundColor(pal().blue)
          .padding({ left: 10, right: 10, top: 7, bottom: 7 })
          .borderRadius(8)
          .onClick(() => {
            if (this.msgInput.trim().length > 0) {
              orderService.addMessageEntry(this.orderId, this.me(), this.msgInput.trim());
              this.msgInput = '';
            }
          })
      }
      .width('100%')
    }
    .width('100%')
    .padding(13)
    .backgroundColor(pal().card)
    .borderRadius(14)
    .border({ width: 1, color: pal().line })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  collabCard() {
    Column({ space: 8 }) {
      Row() {
        Text('协同处置')
          .fontSize(12)
          .fontWeight(FontWeight.Bold)
          .fontColor(pal().ink)
        Blank()
        if (this.o !== undefined && this.o.assignees.length > 0) {
          Text(this.o.assignees.join('、'))
            .fontSize(9)
            .fontColor(pal().blue)
        }
      }
      .width('100%')

      Text(this.o !== undefined && this.o.claimedBy !== '' && this.o.claimedBy !== this.me()
        ? `仅主处理人 ${this.o.claimedBy} 可提交闭环；协同人员可上传图片、补充备注`
        : '主处理人可添加协同人员；协同人员可上传图片、补充备注，仅主负责人提交闭环')
        .fontSize(9)
        .fontColor(pal().faint)
        .width('100%')

      if (this.isMain() && this.o !== undefined && this.o.status === 'processing') {
        Row({ space: 6 }) {
          ForEach(userService.list(), (a: NameOnly) => {
            Text(`+ ${a.name}`)
              .fontSize(9)
              .fontColor(pal().mint)
              .backgroundColor(pal().mintSoft)
              .padding({ left: 8, right: 8, top: 3, bottom: 3 })
              .borderRadius(6)
              .onClick(() => {
                orderService.addCollab(this.orderId, a.name);
                promptAction.showToast({ message: `${a.name} 已加入协同` });
              })
          }, (a: NameOnly) => a.id)
        }
        .width('100%')
      }
    }
    .width('100%')
    .padding(13)
    .backgroundColor(pal().card)
    .borderRadius(14)
    .border({ width: 1, color: pal().line })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  actionCard() {
    Column({ space: 10 }) {
      Row() {
        Text('处置表单')
          .fontSize(12)
          .fontWeight(FontWeight.Bold)
          .fontColor(pal().ink)
        Blank()
        Text('本地暂存 · 联网自动同步')
          .fontSize(8)
          .fontColor(pal().mint)
          .backgroundColor(pal().mintSoft)
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .borderRadius(5)
      }
      .width('100%')

      Text('处置结论')
        .fontSize(10)
        .fontColor(pal().muted)
        .width('100%')

      Row({ space: 6 }) {
        ForEach(CONCLUSIONS, (c: string) => {
          Text(c)
            .fontSize(9)
            .fontColor(this.conclusion === c ? Color.White : pal().ink3)
            .backgroundColor(this.conclusion === c ? pal().mint : pal().soft)
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .borderRadius(7)
            .onClick(() => {
              this.conclusion = c;
            })
        }, (c: string) => `${c}_${this.conclusion === c}`)
      }
      .width('100%')
      .markAnchor({ x: 0 })

      Text('处置模板一键填充')
        .fontSize(9)
        .fontColor(pal().blue)
        .width('100%')
        .onClick(() => {
          if (this.conclusion.length === 0) {
            promptAction.showToast({ message: '请先选择处置结论' });
            return;
          }
          this.fillTemplate();
        })

      TextArea({ placeholder: '文字描述现场处置过程…', text: this.actionText })
        .fontSize(10)
        .height(72)
        .backgroundColor(pal().soft)
        .onChange((v: string) => {
          this.actionText = v;
        })

      Row({ space: 10 }) {
        Text(`现场佐证照片 ${this.photos} 张`)
          .fontSize(9)
          .fontColor(pal().muted)
        Text('＋ 上传照片')
          .fontSize(9)
          .fontColor(pal().blue)
          .backgroundColor(pal().blueSoft)
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .borderRadius(6)
          .onClick(() => {
            this.pickPhotos().catch(() => {});
          })
        Blank()
      }
      .width('100%')

      Row({ space: 12 }) {
        Text('☎ 维保组 138****1120')
          .fontSize(9)
          .fontColor(pal().blue)
          .onClick(() => {
            promptAction.showToast({ message: '已复制维保电话：138****1120' });
          })
        Text('☎ 保卫处 138****2230')
          .fontSize(9)
          .fontColor(pal().blue)
          .onClick(() => {
            promptAction.showToast({ message: '已复制保卫电话：138****2230' });
          })
        Blank()
        Text('应急知识库 ›')
          .fontSize(9)
          .fontColor(pal().orange)
          .onClick(() => {
            this.showKnowledge = !this.showKnowledge;
          })
      }
      .width('100%')

      if (this.showKnowledge) {
        Column({ space: 3 }) {
          Text('· 倾角异常：立即封锁沉降影响区域，禁止车辆碾压，采用钢管支撑并每小时复测')
            .fontSize(9)
            .fontColor(pal().muted)
          Text('· 裂缝发展：贴装裂缝观测标靶量测宽度，裂缝两端打基准点，注浆修补后持续观测')
            .fontSize(9)
            .fontColor(pal().muted)
          Text('· 振动超限：定位振源（车辆/机械/施工），错峰作业或加装减振，复测峰值确认')
            .fontSize(9)
            .fontColor(pal().muted)
        }
        .width('100%')
        .padding(8)
        .backgroundColor(pal().amberSoft)
        .borderRadius(8)
        .alignItems(HorizontalAlign.Start)
      }
    }
    .width('100%')
    .padding(13)
    .backgroundColor(pal().card)
    .borderRadius(14)
    .border({ width: 1, color: pal().line })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  flowActions() {
    Column({ space: 10 }) {
      // 主处理人提交闭环
      if (this.o !== undefined && this.o.status === 'processing' && this.isMain()) {
        Button('提交闭环（进入主管审核）')
          .width('100%')
          .height(40)
          .fontSize(12)
          .fontColor(Color.White)
          .backgroundColor(pal().mint)
          .borderRadius(12)
          .onClick(() => {
            this.submit();
          })
      }

      // 提交人撤回
      if (this.o !== undefined && this.o.status === 'review' && this.o.submitter === this.me()) {
        Button('撤回重填（归档前可撤回）')
          .width('100%')
          .height(38)
          .fontSize(12)
          .fontColor(pal().orange)
          .backgroundColor(pal().orangeSoft)
          .borderRadius(12)
          .onClick(() => {
            orderService.withdraw(this.orderId, this.me());
            promptAction.showToast({ message: '已撤回，退回处理中' });
          })
      }

      // 主管审核
      if (this.o !== undefined && this.o.status === 'review' && userService.isSupervisor()) {
        Column({ space: 8 }) {
          Text('主管审核')
            .fontSize(11)
            .fontWeight(FontWeight.Bold)
            .fontColor(pal().ink)
            .width('100%')
          TextInput({ placeholder: '审核意见 / 驳回理由', text: this.resultText })
            .fontSize(10)
            .height(40)
            .backgroundColor(pal().soft)
            .onChange((v: string) => {
              this.resultText = v;
            })
          Row({ space: 8 }) {
            Button('通过并归档')
              .layoutWeight(1)
              .height(38)
              .fontSize(12)
              .fontColor(Color.White)
              .backgroundColor(pal().mint)
              .borderRadius(12)
              .onClick(() => {
                orderService.reviewOrder(this.orderId, true,
                  this.resultText.trim().length > 0 ? this.resultText.trim() : '复验通过，归档入台账', this.me());
                promptAction.showToast({ message: '已审核归档，记录存入台账' });
              })
            Button('驳回退回')
              .layoutWeight(1)
              .height(38)
              .fontSize(12)
              .fontColor(Color.White)
              .backgroundColor(pal().red)
              .borderRadius(12)
              .onClick(() => {
                if (this.resultText.trim().length === 0) {
                  promptAction.showToast({ message: '请填写驳回理由' });
                  return;
                }
                orderService.reviewOrder(this.orderId, false, this.resultText.trim(), this.me());
                promptAction.showToast({ message: '已驳回，退回主处理人补充材料' });
              })
          }
          .width('100%')

          Text('复检联动：可在工单内下发绑定的复查巡检任务')
            .fontSize(9)
            .fontColor(pal().blue)
            .width('100%')
            .onClick(() => {
              if (this.o === undefined) {
                return;
              }
              patrolCreate(this.o.pointId, this.o.buildingId, this.me(), this.o.id);
            })
        }
        .width('100%')
        .padding(12)
        .backgroundColor(pal().soft)
        .borderRadius(12)
      }

      if (this.o !== undefined && this.o.status === 'review' && this.o.submitter === this.me()) {
        Text('已提交待审核 · 主管归档后不可修改')
          .fontSize(9)
          .fontColor(pal().muted)
          .width('100%')
          .textAlign(TextAlign.Center)
      }
      if (this.o !== undefined && (this.o.status === 'closed' || this.o.status === 'false_alarm')) {
        Text(`已归档（${statusName(this.o.status)}）· ${this.o.archivist} · ${this.fmtFull(this.o.archivedTs)}`)
          .fontSize(10)
          .fontColor(pal().mint)
          .width('100%')
          .textAlign(TextAlign.Center)
        Text(this.o.result)
          .fontSize(9)
          .fontColor(pal().muted)
          .width('100%')
          .textAlign(TextAlign.Center)
      }
    }
    .width('100%')
  }

  @Builder
  aiAnalysisCard() {
    Column({ space: 7 }) {
      Row() {
        Text('异常数据分析建议')
          .fontSize(12)
          .fontWeight(FontWeight.Bold)
          .fontColor(pal().ink)
        Blank()
        Text('本地分析')
          .fontSize(9)
          .fontColor(pal().blue)
      }
      .width('100%')

      Text('根据本工单的传感器类型、异常读数和告警等级生成建议，不会上传数据。')
        .fontSize(9)
        .fontColor(pal().muted)
        .width('100%')

      if (this.aiAnalyzed && this.o !== undefined) {
        Text(`分析：${this.analysisSummary()}`)
          .fontSize(10)
          .fontColor(pal().ink3)
          .width('100%')
        Text(`建议：${this.analysisAdvice()}`)
          .fontSize(10)
          .fontColor(pal().ink3)
          .width('100%')
        Text('提示：这是本地规则辅助判断，不能替代现场核验及结构专业人员评估。')
          .fontSize(8)
          .fontColor(pal().faint)
          .width('100%')
      } else {
        Text('开始分析 ›')
          .fontSize(10)
          .fontColor(pal().blue)
          .onClick(() => {
            this.aiAnalyzed = true;
          })
      }
    }
    .width('100%')
    .padding(13)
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
        Text('工单详情')
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(pal().ink)
        Blank()
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: 12, bottom: 8 })

      Scroll() {
        Column({ space: 10 }) {
          this.baseCard()
          this.priorityCard()
          this.logCard()
          this.messageCard()
          this.collabCard()
          this.aiAnalysisCard()
          if (this.o !== undefined && this.o.status === 'processing' && this.isMain()) {
            this.actionCard()
          }
          if (this.o !== undefined && (this.o.conclusion.length > 0 && this.o.action.length > 0)) {
            Column({ space: 4 }) {
              Text('已提交处置内容')
                .fontSize(11)
                .fontWeight(FontWeight.Bold)
                .fontColor(pal().ink)
                .width('100%')
              Text(`结论：${this.o.conclusion} · 佐证照片 ${this.o.photos} 张 · ${this.fmtFull(this.o.actionTs)}`)
                .fontSize(9)
                .fontColor(pal().muted)
                .width('100%')
              Text(this.o.action)
                .fontSize(10)
                .fontColor(pal().ink3)
                .width('100%')
            }
            .width('100%')
            .padding(13)
            .backgroundColor(pal().card)
            .borderRadius(14)
            .border({ width: 1, color: pal().line })
            .alignItems(HorizontalAlign.Start)
          }
          this.flowActions()
          Text(' ')
            .fontSize(12)
            .padding({ bottom: 24 })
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

/** 日志视图模型（与 FlowEntry 结构一致，避免深链类型推导问题） */
interface FlowEntryView {
  ts: number;
  actor: string;
  text: string;
  kind: string;
}

interface MsgView {
  ts: number;
  actor: string;
  text: string;
}

interface NameOnly {
  id: string;
  name: string;
}

/** 复检联动：主管在工单内下发绑定的复查巡检任务 */
function patrolCreate(pointId: string, buildingId: string, creator: string, orderId: string): void {
  patrolService.create('复查任务', `${buildingId} ${pointId} 复查`, pointId, buildingId,
    creator, '王峰', 24, orderId);
  promptAction.showToast({ message: '已下发复查巡检任务（24 小时内完成）' });
}
