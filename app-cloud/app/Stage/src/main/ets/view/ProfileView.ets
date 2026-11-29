/**
 * 我的 —— 个人中心与系统管理（文档 Tab3）
 *
 * A 个人信息 / B 个人处理记录（本人认领·协同·提交的工单与巡检）/ C 报表中心 /
 * D 消息通知设置 / E 联系人 / F 管理员面板（仅主管）/ G 系统辅助（深色模式等）。
 * 全局维度统计与归档台账检索见「统计分析」页。
 *
 * 归属：C
 */

import { BUILDINGS, BuildingInfo, buildingName } from '../data/IMeasurementRepo';
import { WorkOrder, orderService, typeName, levelName, statusName } from '../service/OrderService';
import { userService, Account } from '../service/UserService';
import { settingsService, AuditEntry, BuildingNotify } from '../service/SettingsService';
import { messageService } from '../service/MessageService';
import { patrolService, PatrolTask } from '../service/PatrolService';
import { pal, Theme, Pal } from '../common/Theme';
import { PhotoPageHeader } from '../common/PhotoPageHeader';
import { promptAction } from '@kit.ArkUI';
import { fileIo } from '@kit.CoreFileKit';
import { picker } from '@kit.CoreFileKit';

interface Contact {
  name: string;
  role: string;
  phone: string;
}

const SEED_CONTACTS: Contact[] = [
  { name: '张工（维保组）', role: '结构维保', phone: '13800001120' },
  { name: '保卫处值班室', role: '安全保卫', phone: '13800002230' },
  { name: '郑州建科加固公司', role: '外部维保单位', phone: '03716688889' }
];

@Component
export struct ProfileView {
  @Prop themeVersion: number = 0;
  @Prop @Watch('onActiveChange') active: boolean = false;
  onLogout: () => void = () => {};
  onOpenOrder: (id: string) => void = () => {};

  @State orders: WorkOrder[] = [];
  @State patrols: PatrolTask[] = [];
  @State recTime: string = '全部';
  @State recStatus: string = '全部';
  @State recTimeDraft: string = '全部';
  @State recStatusDraft: string = '全部';
  @State recExpanded: boolean = false;
  @State ver: number = 0;

  // 报表中心
  @State reportRange: string = '本周';
  @State reportTplSaved: boolean = false;

  // 通知设置
  @State notifyVer: number = 0;
  @State notificationDetail: boolean = false;

  // 联系人
  @State contacts: Contact[] = SEED_CONTACTS.slice();
  @State contactsExpanded: boolean = false;
  @State newContactName: string = '';
  @State newContactPhone: string = '';
  @State showAddContact: boolean = false;
  @State editContactIdx: number = -1;

  private themePal(): Pal {
    const version: number = this.themeVersion;
    return version >= 0 ? pal() : new Pal();
  }

  // 管理员
  @State auditList: AuditEntry[] = [];
  @State auditQuery: string = '';
  @State auditTypeFilter: string = '全部';
  @State noticeTitle: string = '';
  @State noticeBody: string = '';
  @State adminVer: number = 0;
  @State backupDialog: string = '';
  @State backupPassword: string = '';
  @State backupPasswordConfirm: string = '';
  @State backupFileUri: string = '';

  // 排班（主管编辑后的班次覆盖：'白班' / '夜班' / '休息'）
  @State shiftOverride: string[] = [];
  @State scheduleVer: number = 0;

  private orderHandle: number = -1;
  private patrolHandle: number = -1;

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
    this.auditList = settingsService.audits();
  }

  private onActiveChange(): void {
    if (!this.active) {
      return;
    }
    this.orders = orderService.all();
    this.patrols = patrolService.all();
    this.auditList = settingsService.audits();
    this.ver++;
  }

  aboutToDisappear(): void {
    orderService.unsubscribe(this.orderHandle);
    patrolService.unsubscribe(this.patrolHandle);
  }

  private me(): Account {
    const a = userService.me();
    return a === undefined ? {
      id: '', name: '--', role: 'staff', dept: '--', phone: '--', password: ''
    } : a;
  }

  private fmtDay(ts: number): string {
    const d: Date = new Date(ts);
    const two = (n: number): string => n < 10 ? `0${n}` : `${n}`;
    return `${d.getMonth() + 1}-${two(d.getDate())} ${two(d.getHours())}:${two(d.getMinutes())}`;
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
    if (key === 'purple') {
      return p.purple;
    }
    return p.muted;
  }

  // ---------------- B 我的工作台 ----------------

  /** 个人处理记录：本人认领 / 协同 / 提交的工单（按时间、状态检索） */
  private myHandled(): WorkOrder[] {
    const me: string = this.me().name;
    const now: number = Date.now();
    const out: WorkOrder[] = [];
    for (let i = 0; i < this.orders.length; i++) {
      const o: WorkOrder = this.orders[i];
      let hit: boolean = o.claimedBy === me || o.submitter === me;
      for (let j = 0; j < o.assignees.length; j++) {
        if (o.assignees[j] === me) {
          hit = true;
        }
      }
      if (!hit) {
        continue;
      }
      if (this.recTime === '今天' && o.firstTs < now - 86400000) {
        continue;
      }
      if (this.recTime === '近 7 天' && o.firstTs < now - 7 * 86400000) {
        continue;
      }
      if (this.recStatus === '进行中' &&
        !(o.status === 'unclaimed' || o.status === 'processing' || o.status === 'review')) {
        continue;
      }
      if (this.recStatus === '已闭环' &&
        !(o.status === 'closed' || o.status === 'false_alarm')) {
        continue;
      }
      out.push(o);
    }
    return out;
  }

  private visibleHandled(): WorkOrder[] {
    const handled: WorkOrder[] = this.myHandled();
    return this.recExpanded ? handled : handled.slice(0, 2);
  }

  private visibleContacts(): Contact[] {
    return this.contactsExpanded ? this.contacts : this.contacts.slice(0, 2);
  }

  /** 我提交的巡检记录 */
  private myPatrols(): PatrolTask[] {
    const me: string = this.me().name;
    const out: PatrolTask[] = [];
    for (let i = 0; i < this.patrols.length; i++) {
      if (this.patrols[i].assignee === me) {
        out.push(this.patrols[i]);
      }
    }
    return out;
  }

  private filteredAudits(): AuditEntry[] {
    const q: string = this.auditQuery.trim();
    const out: AuditEntry[] = [];
    for (let i = 0; i < this.auditList.length; i++) {
      const e: AuditEntry = this.auditList[i];
      if (this.auditTypeFilter !== '全部' && e.type !== this.auditTypeFilter) {
        continue;
      }
      if (q.length > 0 && e.actor.indexOf(q) < 0 && e.text.indexOf(q) < 0 && e.type.indexOf(q) < 0) {
        continue;
      }
      out.push(e);
    }
    return out;
  }

  private indexOfAccount(name: string): number {
    const all: Account[] = userService.list();
    for (let i = 0; i < all.length; i++) {
      if (all[i].name === name) {
        return i;
      }
    }
    return -1;
  }

  private shiftOf(name: string): string {
    const idx: number = this.indexOfAccount(name);
    if (idx >= 0 && idx < this.shiftOverride.length && this.shiftOverride[idx].length > 0) {
      const v: string = this.shiftOverride[idx];
      if (v === '白班') {
        return '白班 · 08:00-20:00';
      }
      if (v === '夜班') {
        return '夜班 · 20:00-08:00';
      }
      return '休息';
    }
    if (name === '李工') {
      return '值班主管 · 24h 待命';
    }
    if (name === '王峰') {
      return '巡检班 · 08:00-17:00';
    }
    return '白班 · 08:00-20:00';
  }

  /** 主管编辑排班：白班 → 夜班 → 休息 循环 */
  private cycleShift(name: string): void {
    const idx: number = this.indexOfAccount(name);
    if (idx < 0) {
      return;
    }
    while (this.shiftOverride.length <= idx) {
      this.shiftOverride.push('');
    }
    const cur: string = this.shiftOverride[idx];
    this.shiftOverride[idx] = cur === '白班' ? '夜班' : (cur === '夜班' ? '休息' : '白班');
    settingsService.addAudit(this.me().name, '权限变更', `调整 ${name} 排班为 ${this.shiftOverride[idx]}`);
    this.auditList = settingsService.audits();
    this.scheduleVer++;
  }

  // ---------------- C 报表导出 ----------------

  private exportCsv(): void {
    const rows: WorkOrder[] = this.myHandled();
    let csv: string = '工单号,测点,建筑,楼层,类型,等级,处置结论,处置措施,复验结果,触发时间,归档时间,主处理人,审核人\n';
    for (let i = 0; i < rows.length; i++) {
      const o: WorkOrder = rows[i];
      csv += `${o.id},${o.pointId},${buildingName(o.buildingId)},${o.floor},${typeName(o.type)},` +
        `${levelName(o.level)},${o.conclusion},${o.action.replace(/,/g, '，')},${o.result.replace(/,/g, '，')},` +
        `${this.fmtDay(o.firstTs)},${this.fmtDay(o.archivedTs)},${o.claimedBy},${o.archivist}\n`;
    }
    try {
      const ctx = this.getUIContext().getHostContext();
      if (ctx === undefined || ctx === null) {
        return;
      }
      const path: string = `${ctx.cacheDir}/个人处理记录.csv`;
      const file = fileIo.openSync(path,
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      fileIo.writeSync(file.fd, `\uFEFF${csv}`);
      fileIo.closeSync(file);
      promptAction.showToast({ message: `已导出本人处理的 ${rows.length} 条工单（CSV，可用 Excel 打开）` });
      settingsService.addAudit(this.me().name, '报表导出', `导出个人处理记录 CSV，${rows.length} 条`);
      this.auditList = settingsService.audits();
    } catch (_) {
      promptAction.showToast({ message: '导出失败，请重试' });
    }
  }

  private openBackupDialog(mode: string): void {
    this.backupDialog = mode;
    this.backupPassword = '';
    this.backupPasswordConfirm = '';
    this.backupFileUri = '';
  }

  private closeBackupDialog(): void {
    this.backupDialog = '';
    this.backupPassword = '';
    this.backupPasswordConfirm = '';
    this.backupFileUri = '';
  }

  private async exportAccountBackup(): Promise<void> {
    if (this.backupPassword !== this.backupPasswordConfirm) {
      promptAction.showToast({ message: '两次输入的备份口令不一致' });
      return;
    }
    if (this.backupPassword.length < 8) {
      promptAction.showToast({ message: '备份口令至少需要 8 位' });
      return;
    }
    try {
      const ctx = this.getUIContext().getHostContext();
      if (ctx === undefined || ctx === null) {
        throw new Error('无法获取文件保存环境');
      }
      const content: string = await userService.exportEncryptedBackup(this.backupPassword);
      const documentPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(ctx);
      const uris: string[] = await documentPicker.save({
        newFileNames: ['校园健康账号备份'],
        fileSuffixChoices: ['加密账号备份|chbackup']
      });
      if (uris.length === 0) {
        return;
      }
      const file = fileIo.openSync(uris[0],
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      try {
        fileIo.writeSync(file.fd, content);
      } finally {
        fileIo.closeSync(file);
      }
      settingsService.addAudit(this.me().name, '账号备份', `导出加密账号备份，共 ${userService.list().length} 个账号`);
      this.auditList = settingsService.audits();
      this.closeBackupDialog();
      promptAction.showToast({ message: '加密账号备份已保存，请妥善保管备份口令' });
    } catch (err) {
      const message: string = err instanceof Error ? err.message : '导出失败，请重试';
      promptAction.showToast({ message: `账号备份导出失败：${message}` });
    }
  }

  private async chooseAccountBackup(): Promise<void> {
    try {
      const ctx = this.getUIContext().getHostContext();
      if (ctx === undefined || ctx === null) {
        throw new Error('无法获取文件选择环境');
      }
      const documentPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(ctx);
      const uris: string[] = await documentPicker.select({
        fileSuffixFilters: ['校园健康账号备份|.chbackup']
      });
      if (uris.length === 0) {
        return;
      }
      this.backupFileUri = uris[0];
      this.openBackupDialog('import');
      this.backupFileUri = uris[0];
    } catch (err) {
      const message: string = err instanceof Error ? err.message : '文件选择失败';
      promptAction.showToast({ message: `无法选择账号备份：${message}` });
    }
  }

  private async importAccountBackup(): Promise<void> {
    if (this.backupFileUri.length === 0) {
      promptAction.showToast({ message: '请先选择账号备份文件' });
      return;
    }
    try {
      const actor: string = this.me().name;
      const serialized: string = fileIo.readTextSync(this.backupFileUri);
      const count: number = await userService.importEncryptedBackup(serialized, this.backupPassword);
      settingsService.addAudit(actor, '账号恢复', `从加密备份导入 ${count} 个账号`);
      this.auditList = settingsService.audits();
      this.closeBackupDialog();
      promptAction.showToast({ message: `已导入 ${count} 个账号，请重新登录` });
      this.onLogout();
    } catch (err) {
      const message: string = err instanceof Error ? err.message : '导入失败，请检查备份文件和口令';
      promptAction.showToast({ message: `账号备份导入失败：${message}` });
    }
  }

  // ---------------- UI 构建块 ----------------

  @Builder
  cardShell(title: string, note: string) {
    Row() {
      Text(title)
        .fontSize(13)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.themePal().ink)
      Blank()
      Text(note)
        .fontSize(9)
        .fontColor(this.themePal().faint)
    }
    .width('100%')
  }

  @Builder
  barRow(label: string, count: number, max: number, colorKey: string) {
    Row({ space: 8 }) {
      Text(label)
        .fontSize(10)
        .fontColor(this.themePal().muted)
        .width(48)
      Column()
        .height(8)
        .constraintSize({ maxWidth: 200 })
        .width(`${Math.max(4, Math.round(count * 60 / Math.max(1, max)))}%`)
        .backgroundColor(this.colorOf(colorKey))
        .borderRadius(4)
      Blank()
      Text(`${count}`)
        .fontSize(10)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.themePal().ink)
    }
    .width('100%')
  }

  @Builder
  infoCard() {
    Row({ space: 12 }) {
      Column() {
        Text(this.me().name.substring(0, 1))
          .fontSize(20)
          .fontWeight(FontWeight.Bold)
          .fontColor(Color.White)
      }
      .width(52)
      .height(52)
      .borderRadius(16)
      .backgroundColor(this.me().role === 'supervisor' ? this.themePal().purple : this.themePal().mint)
      .justifyContent(FlexAlign.Center)

      Column({ space: 3 }) {
        Row({ space: 6 }) {
          Text(this.me().name)
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.themePal().ink)
          Text(this.me().role === 'supervisor' ? '主管' : (this.me().dept === '巡检班' ? '巡检员' : '值班员'))
            .fontSize(9)
            .fontColor(this.me().role === 'supervisor' ? this.themePal().purple : this.themePal().mint)
            .backgroundColor(this.me().role === 'supervisor' ? this.themePal().purpleSoft : this.themePal().mintSoft)
            .padding({ left: 7, right: 7, top: 2, bottom: 2 })
            .borderRadius(6)
        }
        .width('100%')
        Text(`${this.me().dept} · 工号 ${this.me().id}`)
          .fontSize(10)
          .fontColor(this.themePal().muted)
        Text(`权限：${userService.roleDesc()}`)
          .fontSize(9)
          .fontColor(this.themePal().faint)
          .width('100%')
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
    .width('100%')
    .padding(14)
    .backgroundColor(this.themePal().card)
    .borderRadius(16)
    .border({ width: 1, color: this.themePal().line })
  }

  @Builder
  personalRecordsCard() {
    Column({ space: 8 }) {
      this.cardShell('个人处理记录', '仅本人经手 · 可点开详情')

      Row({ space: 6 }) {
        Text('时间')
          .fontSize(9)
          .fontColor(this.themePal().muted)
        ForEach(['全部', '今天', '近 7 天'], (t: string) => {
          Text(t)
            .fontSize(9)
            .fontColor(this.recTimeDraft === t ? Color.White : this.themePal().ink3)
            .backgroundColor(this.recTimeDraft === t ? this.themePal().blue : this.themePal().soft)
            .padding({ left: 8, right: 8, top: 3, bottom: 3 })
            .borderRadius(6)
            .onClick(() => {
              this.recTimeDraft = t;
            })
        }, (t: string) => `rt_${t}_${this.recTimeDraft}`)
        Blank()
        Text('状态')
          .fontSize(9)
          .fontColor(this.themePal().muted)
        ForEach(['全部', '进行中', '已闭环'], (s: string) => {
          Text(s)
            .fontSize(9)
            .fontColor(this.recStatusDraft === s ? Color.White : this.themePal().ink3)
            .backgroundColor(this.recStatusDraft === s ? this.themePal().blue : this.themePal().soft)
            .padding({ left: 8, right: 8, top: 3, bottom: 3 })
            .borderRadius(6)
            .onClick(() => {
              this.recStatusDraft = s;
            })
        }, (s: string) => `rs_${s}_${this.recStatusDraft}`)
      }
      .width('100%')

      Row() {
        Blank()
        Button('确定')
          .fontSize(10)
          .height(28)
          .padding({ left: 16, right: 16 })
          .fontColor(Color.White)
          .backgroundColor(this.themePal().blue)
          .borderRadius(8)
          .onClick(() => {
            this.recTime = this.recTimeDraft;
            this.recStatus = this.recStatusDraft;
            this.recExpanded = false;
          })
      }
      .width('100%')

      if (this.myHandled().length === 0) {
        Text('暂无本人经手的工单记录')
          .fontSize(10)
          .fontColor(this.themePal().faint)
          .width('100%')
          .textAlign(TextAlign.Center)
          .padding(8)
      }
      ForEach(this.visibleHandled(), (o: WorkOrder) => {
        Row({ space: 6 }) {
          Text(levelName(o.level))
            .fontSize(8)
            .fontColor(o.level >= 3 ? Color.White : this.themePal().ink3)
            .backgroundColor(o.level >= 3 ? this.themePal().red : (o.level === 2 ? this.themePal().orange : this.themePal().amber))
            .padding({ left: 5, right: 5, top: 2, bottom: 2 })
            .borderRadius(4)
          Text(o.pointId)
            .fontSize(10)
            .fontColor(this.themePal().ink)
          Text(typeName(o.type))
            .fontSize(8)
            .fontColor(this.themePal().muted)
          Blank()
          Text(statusName(o.status))
            .fontSize(8)
            .fontColor(this.themePal().muted)
          Text(this.fmtDay(o.firstTs))
            .fontSize(8)
            .fontColor(this.themePal().faint)
          Text('›')
            .fontSize(10)
            .fontColor(this.themePal().blue)
        }
        .width('100%')
        .padding(7)
        .backgroundColor(this.themePal().soft)
        .borderRadius(8)
        .onClick(() => {
          this.onOpenOrder(o.id);
        })
      }, (o: WorkOrder) => `pr_${o.id}_${o.status}_${o.claimedBy}`)

      if (this.myHandled().length > 2) {
        Row() {
          Button(this.recExpanded ? '收起' : '展开')
            .fontSize(9)
            .height(26)
            .padding({ left: 18, right: 18 })
            .fontColor(this.themePal().blue)
            .backgroundColor(this.themePal().soft)
            .borderRadius(8)
            .onClick(() => {
              this.recExpanded = !this.recExpanded;
            })
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
      }

      Row() {
        Text('我的巡检记录')
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.themePal().ink3)
        Blank()
        Text(`${this.myPatrols().length} 条`)
          .fontSize(8)
          .fontColor(this.themePal().faint)
      }
      .width('100%')

      if (this.myPatrols().length === 0) {
        Text('暂无本人巡检记录')
          .fontSize(10)
          .fontColor(this.themePal().faint)
          .width('100%')
          .textAlign(TextAlign.Center)
          .padding(6)
      }
      ForEach(this.myPatrols(), (t: PatrolTask) => {
        Column({ space: 1 }) {
          Text(`${t.kind} · ${t.title} · ${t.status}`)
            .fontSize(9)
            .fontColor(this.themePal().ink)
            .width('100%')
          if (t.status === '已完成') {
            Text(t.record)
              .fontSize(8)
              .fontColor(this.themePal().muted)
              .width('100%')
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }
        .width('100%')
        .padding(6)
        .backgroundColor(this.themePal().soft)
        .borderRadius(7)
        .alignItems(HorizontalAlign.Start)
      }, (t: PatrolTask) => `mp_${t.id}_${t.status}`)
    }
    .width('100%')
    .padding(14)
    .backgroundColor(this.themePal().card)
    .borderRadius(16)
    .border({ width: 1, color: this.themePal().line })
    .alignItems(HorizontalAlign.Start)
  }
  @Builder
  scheduleCard() {
    Column({ space: 8 }) {
      this.cardShell('值班排班', userService.isSupervisor() ? '主管可查看/编辑全员' : '仅查看本人')
      ForEach(userService.isSupervisor() ? userService.list() : [this.me()], (a: Account) => {
        Row() {
          Text(a.name)
            .fontSize(10)
            .fontColor(this.themePal().ink)
            .width(56)
          Text(this.shiftOf(a.name))
            .fontSize(10)
            .fontColor(this.themePal().muted)
            .layoutWeight(1)
          if (userService.isSupervisor()) {
            Text('编辑')
              .fontSize(9)
              .fontColor(this.themePal().blue)
              .onClick(() => {
                this.cycleShift(a.name);
                promptAction.showToast({ message: `${a.name} 班次已调整并写入审计` });
              })
          }
        }
        .width('100%')
        .padding(7)
        .backgroundColor(this.themePal().soft)
        .borderRadius(8)
      }, (a: Account) => `sch_${a.id}_${this.scheduleVer}_${this.shiftOf(a.name)}`)
    }
    .width('100%')
    .padding(14)
    .backgroundColor(this.themePal().card)
    .borderRadius(16)
    .border({ width: 1, color: this.themePal().line })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  reportCard() {
    Column({ space: 8 }) {
      this.cardShell('报表中心', '一键生成 · 无需重复选时间')

      Row({ space: 8 }) {
        ForEach(['本周', '本月'], (r: string) => {
          Text(r)
            .fontSize(9)
            .fontColor(this.reportRange === r ? Color.White : this.themePal().ink3)
            .backgroundColor(this.reportRange === r ? this.themePal().mint : this.themePal().soft)
            .padding({ left: 10, right: 10, top: 4, bottom: 4 })
            .borderRadius(7)
            .onClick(() => {
              this.reportRange = r;
            })
        }, (r: string) => `${r}_${this.reportRange}`)

        Text(this.reportTplSaved ? '模板已保存' : '保存为模板')
          .fontSize(9)
          .fontColor(this.themePal().blue)
          .backgroundColor(this.themePal().blueSoft)
          .padding({ left: 10, right: 10, top: 4, bottom: 4 })
          .borderRadius(7)
          .onClick(() => {
            this.reportTplSaved = true;
            promptAction.showToast({ message: `已保存「${this.reportRange}报表」模板，下次一键生成` });
          })
      }
      .width('100%')

      Button(this.reportTplSaved ? `一键生成${this.reportRange}报表（CSV）` : '导出个人处理记录（CSV / Excel 可打开）')
        .width('100%')
        .height(38)
        .fontSize(11)
        .fontColor(Color.White)
        .backgroundColor(this.themePal().blue)
        .borderRadius(10)
        .onClick(() => {
          this.exportCsv();
        })

      Text('打包导出【表格 + 现场佐证图片压缩包】与 PDF 版式在正式版接入组件库生成')
        .fontSize(8)
        .fontColor(this.themePal().faint)
        .width('100%')
    }
    .width('100%')
    .padding(14)
    .backgroundColor(this.themePal().card)
    .borderRadius(16)
    .border({ width: 1, color: this.themePal().line })
    .alignItems(HorizontalAlign.Start)
  }

  private notifyLabel(v: BuildingNotify): string {
    if (v === 'all') {
      return '全部消息';
    }
    if (v === 'urgent_only') {
      return '仅紧急';
    }
    return '关闭';
  }

  @Builder
  notificationTaskCard() {
    Row({ space: 10 }) {
      Column() {}
        .width(4)
        .height(42)
        .borderRadius(2)
        .backgroundColor(this.themePal().blue)

      Column({ space: 4 }) {
        Row() {
          Text('消息通知设置')
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.themePal().ink)
          Blank()
          Text('告警提醒与订阅策略')
            .fontSize(9)
            .fontColor(this.themePal().muted)
        }
        .width('100%')
        Text('设置紧急告警、提示音及各建筑的通知方式')
          .fontSize(9)
          .fontColor(this.themePal().muted)
          .width('100%')
        Text('进入设置 ›')
          .fontSize(9)
          .fontColor(this.themePal().blue)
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
    .onClick(() => {
      this.notificationDetail = true;
    })
  }

  @Builder
  notifyCard() {
    Column({ space: 8 }) {
      this.cardShell('消息通知设置', '')

      Row() {
        Text('紧急告警弹窗 + 震动')
          .fontSize(10)
          .fontColor(this.themePal().text)
          .layoutWeight(1)
        Toggle({ type: ToggleType.Switch, isOn: settingsService.emergencyPopup })
          .selectedColor(this.themePal().mint)
          .onChange((v: boolean) => {
            settingsService.setEmergencyPopup(v);
            this.notifyVer++;
          })
      }
      .width('100%')

      Row() {
        Text('一般告警应用内消息提醒')
          .fontSize(10)
          .fontColor(this.themePal().text)
          .layoutWeight(1)
        Toggle({ type: ToggleType.Switch, isOn: settingsService.generalInApp })
          .selectedColor(this.themePal().mint)
          .onChange((v: boolean) => {
            settingsService.setGeneralInApp(v);
            this.notifyVer++;
          })
      }
      .width('100%')

      Row() {
        Text('订阅超限告警（越限即报）')
          .fontSize(10)
          .fontColor(this.themePal().text)
          .layoutWeight(1)
        Toggle({ type: ToggleType.Switch, isOn: settingsService.subOverLimit })
          .selectedColor(this.themePal().mint)
          .onChange((v: boolean) => {
            settingsService.setSubOverLimit(v);
            this.notifyVer++;
          })
      }
      .width('100%')

      Row() {
        Text('订阅临近阈值预警')
          .fontSize(10)
          .fontColor(this.themePal().text)
          .layoutWeight(1)
        Toggle({ type: ToggleType.Switch, isOn: settingsService.subNear })
          .selectedColor(this.themePal().mint)
          .onChange((v: boolean) => {
            settingsService.setSubNear(v);
            this.notifyVer++;
          })
      }
      .width('100%')

      Row() {
        Text('订阅设备离线恢复通知')
          .fontSize(10)
          .fontColor(this.themePal().text)
          .layoutWeight(1)
        Toggle({ type: ToggleType.Switch, isOn: settingsService.subOfflineRecover })
          .selectedColor(this.themePal().mint)
          .onChange((v: boolean) => {
            settingsService.setSubOfflineRecover(v);
            this.notifyVer++;
          })
      }
      .width('100%')

      Row() {
        Text('提示音：紧急 / 一般')
          .fontSize(10)
          .fontColor(this.themePal().text)
          .layoutWeight(1)
        Text(`${settingsService.soundEmergency} / ${settingsService.soundGeneral}`)
          .fontSize(9)
          .fontColor(this.themePal().blue)
          .onClick(() => {
            const e: string = settingsService.soundEmergency === '强提醒' ? '标准' : '强提醒';
            settingsService.setSoundEmergency(e);
            const g: string = settingsService.soundGeneral === '标准' ? '静音' : '标准';
            settingsService.setSoundGeneral(g);
            this.notifyVer++;
          })
      }
      .width('100%')

      Text('分建筑独立通知策略')
        .fontSize(10)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.themePal().ink3)
        .width('100%')
      ForEach(BUILDINGS, (b: BuildingInfo) => {
        Row() {
          Text(b.name)
            .fontSize(10)
            .fontColor(this.themePal().text)
            .layoutWeight(1)
          Text(this.notifyLabel(settingsService.notifyOf(b.id)))
            .fontSize(9)
            .fontColor(this.themePal().blue)
            .backgroundColor(this.themePal().blueSoft)
            .padding({ left: 8, right: 8, top: 3, bottom: 3 })
            .borderRadius(6)
            .onClick(() => {
              const cur: BuildingNotify = settingsService.notifyOf(b.id);
              const next: BuildingNotify = cur === 'all' ? 'urgent_only' : (cur === 'urgent_only' ? 'off' : 'all');
              settingsService.setNotifyOf(b.id, next);
              this.notifyVer++;
            })
        }
        .width('100%')
        .padding(5)
      }, (b: BuildingInfo) => `bn_${b.id}_${this.notifyVer}`)
    }
    .width('100%')
    .padding(14)
    .backgroundColor(this.themePal().card)
    .borderRadius(16)
    .border({ width: 1, color: this.themePal().line })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  contactCard() {
    Column({ space: 8 }) {
      Row() {
        Text('联系人管理')
          .fontSize(13)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.themePal().ink)
        Blank()
        if (userService.isSupervisor()) {
          Text('＋ 新增')
            .fontSize(10)
            .fontColor(this.themePal().blue)
            .onClick(() => {
              this.editContactIdx = -1;
              this.newContactName = '';
              this.newContactPhone = '';
              this.showAddContact = !this.showAddContact;
            })
        } else {
          Text('仅查看 / 一键拨号')
            .fontSize(9)
            .fontColor(this.themePal().faint)
        }
      }
      .width('100%')

      if (this.showAddContact) {
        Row({ space: 6 }) {
          TextInput({ placeholder: '姓名', text: this.newContactName })
            .fontSize(10)
            .height(30)
            .backgroundColor(this.themePal().soft)
            .layoutWeight(1)
            .onChange((v: string) => {
              this.newContactName = v;
            })
          TextInput({ placeholder: '电话', text: this.newContactPhone })
            .fontSize(10)
            .height(30)
            .backgroundColor(this.themePal().soft)
            .layoutWeight(1)
            .onChange((v: string) => {
              this.newContactPhone = v;
            })
          Text('保存')
            .fontSize(9)
            .fontColor(Color.White)
            .backgroundColor(this.themePal().mint)
            .padding({ left: 8, right: 8, top: 6, bottom: 6 })
            .borderRadius(7)
            .onClick(() => {
              if (this.newContactName.trim().length > 0 && this.newContactPhone.trim().length > 0) {
                if (this.editContactIdx >= 0 && this.editContactIdx < this.contacts.length) {
                  const oldRole: string = this.contacts[this.editContactIdx].role;
                  this.contacts[this.editContactIdx] = {
                    name: this.newContactName.trim(),
                    role: oldRole,
                    phone: this.newContactPhone.trim()
                  };
                  settingsService.addAudit(this.me().name, '权限变更', `编辑联系人 ${this.newContactName.trim()}`);
                } else {
                  this.contacts.push({
                    name: this.newContactName.trim(), role: '新增联系人', phone: this.newContactPhone.trim()
                  });
                  settingsService.addAudit(this.me().name, '权限变更', `新增联系人 ${this.newContactName.trim()}`);
                }
                this.auditList = settingsService.audits();
                this.newContactName = '';
                this.newContactPhone = '';
                this.editContactIdx = -1;
                this.showAddContact = false;
                this.ver++;
                promptAction.showToast({ message: '联系人已保存' });
              }
            })
        }
        .width('100%')
      }

      ForEach(this.visibleContacts(), (c: Contact, idx?: number) => {
        Row() {
          Column({ space: 1 }) {
            Text(c.name)
              .fontSize(10)
              .fontColor(this.themePal().ink)
            Text(c.role)
              .fontSize(8)
              .fontColor(this.themePal().faint)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          Text(c.phone)
            .fontSize(9)
            .fontColor(this.themePal().muted)
            .margin({ right: 8 })
          if (userService.isSupervisor()) {
            Text('编辑')
              .fontSize(9)
              .fontColor(this.themePal().blue)
              .backgroundColor(this.themePal().blueSoft)
              .padding({ left: 8, right: 8, top: 3, bottom: 3 })
              .borderRadius(6)
              .margin({ right: 6 })
              .onClick(() => {
                const i: number = idx === undefined ? -1 : idx;
                if (i >= 0) {
                  this.editContactIdx = i;
                  this.newContactName = this.contacts[i].name;
                  this.newContactPhone = this.contacts[i].phone;
                  this.showAddContact = true;
                }
              })
          }
          Text('拨打')
            .fontSize(9)
            .fontColor(Color.White)
            .backgroundColor(this.themePal().mint)
            .padding({ left: 8, right: 8, top: 3, bottom: 3 })
            .borderRadius(6)
            .onClick(() => {
              promptAction.showToast({ message: `正在呼叫 ${c.name} ${c.phone}（演示环境）` });
            })
        }
        .width('100%')
        .padding(7)
        .backgroundColor(this.themePal().soft)
        .borderRadius(8)
      }, (c: Contact) => `${c.name}_${c.phone}_${this.editContactIdx}`)

      if (this.contacts.length > 2) {
        Row() {
          Button(this.contactsExpanded ? '收起' : '展开')
            .fontSize(9)
            .height(26)
            .padding({ left: 18, right: 18 })
            .fontColor(this.themePal().blue)
            .backgroundColor(this.themePal().soft)
            .borderRadius(8)
            .onClick(() => {
              this.contactsExpanded = !this.contactsExpanded;
            })
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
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
  adminCard() {
    if (userService.isSupervisor()) {
      Column({ space: 10 }) {
        this.cardShell('管理员面板', '仅主管可见')

        Text('账号与角色权限')
          .fontSize(10)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.themePal().ink3)
          .width('100%')
        ForEach(userService.list(), (a: Account) => {
          Row() {
            Text(`${a.name}（${a.dept}）`)
              .fontSize(10)
              .fontColor(this.themePal().text)
              .layoutWeight(1)
            Text(a.role === 'supervisor' ? '主管' : '一线')
              .fontSize(9)
              .fontColor(a.role === 'supervisor' ? this.themePal().purple : this.themePal().mint)
              .backgroundColor(a.role === 'supervisor' ? this.themePal().purpleSoft : this.themePal().mintSoft)
              .padding({ left: 8, right: 8, top: 3, bottom: 3 })
              .borderRadius(6)
              .onClick(() => {
                const next = a.role === 'supervisor' ? 'staff' : 'supervisor';
                userService.setRole(a.id, next, this.me().name);
                settingsService.addAudit(this.me().name, '权限变更',
                  `${a.name} 角色调整为${next === 'supervisor' ? '主管' : '一线'}`);
                this.auditList = settingsService.audits();
                this.adminVer++;
                this.ver++;
                promptAction.showToast({ message: `${a.name} 已调整为${next === 'supervisor' ? '主管' : '一线'}` });
              })
          }
          .width('100%')
          .padding(6)
          .backgroundColor(this.themePal().soft)
          .borderRadius(8)
        }, (a: Account) => `acc_${a.id}_${a.role}_${this.adminVer}`)

        Row({ space: 8 }) {
          Button('导出账号备份')
            .fontSize(10)
            .layoutWeight(1)
            .onClick(() => this.openBackupDialog('export'))
          Button('导入账号备份')
            .fontSize(10)
            .layoutWeight(1)
            .onClick(() => this.chooseAccountBackup())
        }
        .width('100%')

        if (this.backupDialog.length > 0) {
          Column({ space: 8 }) {
            Text(this.backupDialog === 'export' ? '导出加密账号备份' : '导入并替换本机账号')
              .fontSize(12)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.themePal().ink)
              .width('100%')
            Text(this.backupDialog === 'export'
              ? '备份文件包含账号密码等敏感信息，将使用备份口令加密。请牢记口令并妥善保管文件。'
              : '导入会替换本机全部账号，并退出当前登录。请输入创建备份时设置的口令。')
              .fontSize(9)
              .fontColor(this.themePal().muted)
              .width('100%')
            TextInput({ placeholder: '备份口令', text: this.backupPassword })
              .fontSize(11)
              .height(36)
              .type(InputType.Password)
              .backgroundColor(this.themePal().soft)
              .onChange((value: string) => this.backupPassword = value)
            if (this.backupDialog === 'export') {
              TextInput({ placeholder: '再次输入备份口令', text: this.backupPasswordConfirm })
                .fontSize(11)
                .height(36)
                .type(InputType.Password)
                .backgroundColor(this.themePal().soft)
                .onChange((value: string) => this.backupPasswordConfirm = value)
            }
            Row({ space: 8 }) {
              Button('取消')
                .fontSize(10)
                .layoutWeight(1)
                .onClick(() => this.closeBackupDialog())
              Button(this.backupDialog === 'export' ? '加密并保存' : '确认导入并替换')
                .fontSize(10)
                .layoutWeight(1)
                .onClick(() => {
                  if (this.backupDialog === 'export') {
                    this.exportAccountBackup();
                  } else {
                    this.importAccountBackup();
                  }
                })
            }
            .width('100%')
          }
          .width('100%')
          .padding(10)
          .backgroundColor(this.themePal().card)
          .borderRadius(10)
          .border({ width: 1, color: this.themePal().line })
        }

        Text('板端固定分级阈值（与设备一致）')
          .fontSize(10)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.themePal().ink3)
          .width('100%')
        Text(`倾角 deg · 关注/预警/紧急：${settingsService.thresholdsFor('tilt').join(' / ')}`)
          .fontSize(10)
          .fontColor(this.themePal().text)
          .width('100%')
        Text(`裂缝 mm · 预警/紧急：${settingsService.thresholdsFor('crack')[0]} / ${settingsService.thresholdsFor('crack')[1]}`)
          .fontSize(10)
          .fontColor(this.themePal().text)
          .width('100%')
        Text('振动 g · 仅展示趋势，不参与分级')
          .fontSize(10)
          .fontColor(this.themePal().text)
          .width('100%')
        Text(`温度 ℃ · 关注/预警/紧急 ${settingsService.thresholdsFor('temp').join(' / ')}`)
          .fontSize(10)
          .fontColor(this.themePal().text)
          .width('100%')
        Text('温度按阈值参与告警分级；湿度仅显示')
          .fontSize(9)
          .fontColor(this.themePal().muted)
          .width('100%')

        Text('系统公告（全员打开 APP 接收）')
          .fontSize(10)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.themePal().ink3)
          .width('100%')
        Row({ space: 6 }) {
          TextInput({ placeholder: '公告标题', text: this.noticeTitle })
            .fontSize(10)
            .height(32)
            .backgroundColor(this.themePal().soft)
            .layoutWeight(1)
            .onChange((v: string) => {
              this.noticeTitle = v;
            })
          Text('发布')
            .fontSize(9)
            .fontColor(Color.White)
            .backgroundColor(this.themePal().purple)
            .padding({ left: 10, right: 10, top: 7, bottom: 7 })
            .borderRadius(7)
            .onClick(() => {
              if (this.noticeTitle.trim().length === 0) {
                return;
              }
              messageService.push('公告', `系统公告：${this.noticeTitle.trim()}`,
                this.noticeBody.length > 0 ? this.noticeBody : '请及时知悉。', '');
              settingsService.addAudit(this.me().name, '公告', `发布公告：${this.noticeTitle.trim()}`);
              this.auditList = settingsService.audits();
              this.noticeTitle = '';
              promptAction.showToast({ message: '公告已发布，全员可见' });
            })
        }
        .width('100%')

        Row() {
          Text('系统操作审计日志')
            .fontSize(10)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.themePal().ink3)
          Blank()
          Text(`${this.filteredAudits().length}/${this.auditList.length} 条`)
            .fontSize(8)
            .fontColor(this.themePal().faint)
        }
        .width('100%')

        TextInput({ placeholder: '按操作人 / 内容检索…', text: this.auditQuery })
          .fontSize(9)
          .height(30)
          .backgroundColor(this.themePal().soft)
          .onChange((v: string) => {
            this.auditQuery = v;
          })

        Row({ space: 5 }) {
          ForEach(['全部', '阈值修改', '告警屏蔽', '权限变更', '公告'], (t: string) => {
            Text(t)
              .fontSize(8)
              .fontColor(this.auditTypeFilter === t ? Color.White : this.themePal().muted)
              .backgroundColor(this.auditTypeFilter === t ? this.themePal().purple : this.themePal().soft)
              .padding({ left: 7, right: 7, top: 3, bottom: 3 })
              .borderRadius(6)
              .onClick(() => {
                this.auditTypeFilter = t;
              })
          }, (t: string) => `${t}_${this.auditTypeFilter}`)
        }
        .width('100%')

        ForEach(this.filteredAudits().slice(0, 10), (e: AuditEntry) => {
          Column({ space: 1 }) {
            Text(`[${e.type}] ${e.text}`)
              .fontSize(9)
              .fontColor(this.themePal().ink3)
              .width('100%')
            Text(`${e.actor} · ${this.fmtDay(e.ts)}`)
              .fontSize(8)
              .fontColor(this.themePal().faint)
              .width('100%')
          }
          .width('100%')
          .padding(6)
          .backgroundColor(this.themePal().soft)
          .borderRadius(6)
          .alignItems(HorizontalAlign.Start)
        }, (e: AuditEntry) => `au_${e.ts}_${e.type}_${this.auditQuery}_${this.auditTypeFilter}`)
      }
      .width('100%')
      .padding(14)
      .backgroundColor(this.themePal().card)
      .borderRadius(16)
      .border({ width: 1, color: this.themePal().purple })
      .alignItems(HorizontalAlign.Start)
    }
  }

  @Builder
  infoRow(label: string, value: string) {
    Row() {
      Text(label)
        .fontSize(10)
        .fontColor(this.themePal().muted)
        .width(64)
      Text(value)
        .fontSize(10)
        .fontColor(this.themePal().text)
        .layoutWeight(1)
    }
    .width('100%')
    .padding({ top: 3, bottom: 3 })
  }

  @Builder
  systemCard() {
    Column({ space: 8 }) {
      this.cardShell('系统设置', '')

      Row() {
        Text('深色模式（夜班值守）')
          .fontSize(10)
          .fontColor(this.themePal().text)
          .layoutWeight(1)
        Toggle({ type: ToggleType.Switch, isOn: Theme.isDark() })
          .selectedColor(this.themePal().purple)
          .onChange((v: boolean) => {
            Theme.setDark(v);
            this.ver++;
          })
      }
      .width('100%')

      this.infoRow('版本', 'v1.0（演示版）')

      Row() {
        Text('版本更新提示')
          .fontSize(10)
          .fontColor(this.themePal().text)
          .layoutWeight(1)
        Text('检查更新')
          .fontSize(9)
          .fontColor(this.themePal().blue)
          .backgroundColor(this.themePal().blueSoft)
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .borderRadius(6)
          .onClick(() => {
            promptAction.showToast({ message: '当前已是最新版本 v1.0' });
          })
      }
      .width('100%')

      this.infoRow('关于', '校园建筑健康状态监测与预警系统 · OpenHarmony 端侧')
      this.infoRow('数据说明', '界面背景照片来自 Pexels 免费图库')

      Button('退出登录')
        .width('100%')
        .height(38)
        .fontSize(12)
        .fontColor(this.themePal().red)
        .backgroundColor(this.themePal().redSoft)
        .borderRadius(10)
        .onClick(() => {
          this.onLogout();
        })
    }
    .width('100%')
    .padding(14)
    .backgroundColor(this.themePal().card)
    .borderRadius(16)
    .border({ width: 1, color: this.themePal().line })
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Column() {
      if (this.notificationDetail) {
        Row({ space: 12 }) {
          Text('‹ 返回')
            .fontSize(12)
            .fontColor(this.themePal().blue)
            .onClick(() => {
              this.notificationDetail = false;
            })
          Text('消息通知设置')
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.themePal().ink)
          Blank()
        }
        .width('100%')
        .height(50)
        .padding({ left: 16, right: 16 })
        .backgroundColor(this.themePal().card)
      } else {
        PhotoPageHeader({
          title: '我的',
          subtitle: '个人中心 · 个人记录 · 报表 · 系统管理',
          kind: 'library2',
          badge: this.me().role === 'supervisor' ? '主管' : '一线',
          themeVersion: this.themeVersion
        })
      }

      Scroll() {
        Column({ space: 10 }) {
          if (this.notificationDetail) {
            this.notifyCard()
          } else {
            this.infoCard()
            this.personalRecordsCard()
            this.scheduleCard()
            this.reportCard()
            this.notificationTaskCard()
            this.contactCard()
            this.adminCard()
            this.systemCard()

            Text('本页仅展示与角色匹配的功能 · 实时监控在监测页，工单流转在待办页')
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
