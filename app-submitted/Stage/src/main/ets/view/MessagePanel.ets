/**
 * 消息中心 —— 文档 Tab2 板块D / Tab3 板块D 消息筛选
 *
 * 新告警 / 转派移交 / 闭环 / 巡检 / 超时 / 升级 / 公告；
 * 支持已读未读筛选、批量标为已读；点击消息直达对应工单详情。
 *
 * 归属：C
 */

import { AppMessage, messageService } from '../service/MessageService';
import { pal } from '../common/Theme';
import { PhotoPageHeader } from '../common/PhotoPageHeader';
import { agoText } from '../common/PointMeta';

@Component
export struct MessagePanel {
  @StorageProp('themeVer') tv: number = 0;
  onBack: () => void = () => {};
  onOpenOrder: (id: string) => void = () => {};

  @State list: AppMessage[] = [];
  @State filter: string = '全部';

  private handle: number = -1;

  aboutToAppear(): void {
    this.handle = messageService.subscribe((list: AppMessage[]) => {
      this.list = list;
    });
  }

  aboutToDisappear(): void {
    messageService.unsubscribe(this.handle);
  }

  private filtered(): AppMessage[] {
    if (this.filter === '未读') {
      const out: AppMessage[] = [];
      for (let i = 0; i < this.list.length; i++) {
        if (!this.list[i].read) {
          out.push(this.list[i]);
        }
      }
      return out;
    }
    if (this.filter === '已读') {
      const out2: AppMessage[] = [];
      for (let i = 0; i < this.list.length; i++) {
        if (this.list[i].read) {
          out2.push(this.list[i]);
        }
      }
      return out2;
    }
    return this.list;
  }

  private kindColor(kind: string): string {
    if (kind === '升级' || kind === '超时') {
      return pal().red;
    }
    if (kind === '新告警') {
      return pal().orange;
    }
    if (kind === '闭环') {
      return pal().mint;
    }
    if (kind === '巡检') {
      return pal().blue;
    }
    if (kind === '公告') {
      return pal().purple;
    }
    return pal().blue;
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
        Text('消息中心')
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(pal().ink)
        Blank()
        Text('全部已读')
          .fontSize(10)
          .fontColor(pal().mint)
          .onClick(() => {
            messageService.markAllRead();
          })
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: 12, bottom: 8 })

      Row({ space: 6 }) {
        ForEach(['全部', '未读', '已读'], (s: string) => {
          Text(s)
            .fontSize(10)
            .fontColor(this.filter === s ? Color.White : pal().muted)
            .backgroundColor(this.filter === s ? pal().mint : pal().card)
            .padding({ left: 12, right: 12, top: 5, bottom: 5 })
            .borderRadius(13)
            .border({ width: 1, color: this.filter === s ? pal().mint : pal().line })
            .onClick(() => {
              this.filter = s;
            })
        }, (s: string) => s)
      }
      .width('100%')
      .padding({ left: 14, right: 14, bottom: 8 })

      Scroll() {
        Column({ space: 8 }) {
          if (this.filtered().length === 0) {
            Text('暂无消息')
              .fontSize(11)
              .fontColor(pal().faint)
              .width('100%')
              .textAlign(TextAlign.Center)
              .padding(30)
          }
          ForEach(this.filtered(), (m: AppMessage) => {
            Column({ space: 4 }) {
              Row({ space: 6 }) {
                Text(m.kind)
                  .fontSize(8)
                  .fontColor(Color.White)
                  .backgroundColor(this.kindColor(m.kind))
                  .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                  .borderRadius(5)
                Text(m.title)
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(pal().ink)
                  .layoutWeight(1)
                if (!m.read) {
                  Column()
                    .width(7)
                    .height(7)
                    .borderRadius(4)
                    .backgroundColor(pal().red)
                }
              }
              .width('100%')

              Text(m.body)
                .fontSize(9)
                .fontColor(pal().muted)
                .width('100%')

              Text(agoText(m.ts))
                .fontSize(8)
                .fontColor(pal().faint)
                .width('100%')
            }
            .width('100%')
            .padding(11)
            .backgroundColor(m.read ? pal().card : pal().blueSoft)
            .borderRadius(12)
            .border({ width: 1, color: m.read ? pal().line : pal().blue })
            .onClick(() => {
              messageService.markRead(m.id);
              if (m.orderId.length > 0) {
                this.onOpenOrder(m.orderId);
              }
            })
          }, (m: AppMessage) => `${m.id}_${m.read}`)

          Text('消息按「我的 - 消息通知设置」中的订阅策略生成 · 点击消息直达对应工单')
            .fontSize(8)
            .fontColor(pal().faint)
            .width('100%')
            .textAlign(TextAlign.Center)
            .padding({ top: 6, bottom: 20 })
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
