/**
 * 页面照片头图 —— 浅色纸面
 *
 * 用于预警、统计、我的等一级页面的顶部：真实校园照片 + 白色渐变，
 * 深色标题叠在照片上。下面的内容仍使用整页淡化照片背景。
 */

import { ThemeIsDark } from './PhotoBackdrop';
import { pal, Theme, Pal } from './Theme';

@Component
export struct PhotoPageHeader {
  @Prop themeVersion: number = 0;
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop kind: string = 'campus';
  @Prop badge: string = '';
  @Prop badgeColor: string = '#12232F';
  @Prop showThemeToggle: boolean = false;

  private themePal(): Pal {
    const version: number = this.themeVersion;
    return version >= 0 ? pal() : new Pal();
  }

  private isDark(): boolean {
    const version: number = this.themeVersion;
    return version >= 0 && ThemeIsDark();
  }

  build() {
    Stack({ alignContent: Alignment.BottomStart }) {
      Row() {
        Column({ space: 2 }) {
          Row() {
            Text(this.title)
              .fontSize(22)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.themePal().ink)

            if (this.showThemeToggle) {
              Column() {
                Text('◐')
                  .fontSize(22)
                  .fontColor(this.isDark() ? Color.White : Color.Black)
                  .textAlign(TextAlign.Center)
                  .width(22)
                  .height(22)
                  .offset({ y: -6 })
              }
              .margin({ left: 8 })
              .onClick(() => {
                Theme.setDark(!Theme.isDark());
              })
            }
          }
          .alignItems(VerticalAlign.Top)

          Text(this.subtitle)
            .fontSize(10)
            .fontColor(this.themePal().muted)
        }
        .alignItems(HorizontalAlign.Start)

        Blank()

        Row({ space: 6 }) {
          if (this.badge.length > 0) {
            Text(this.badge)
              .fontSize(9)
              .fontColor(this.isDark() ? Color.White : this.badgeColor)
              .backgroundColor(this.themePal().card)
              .padding({ left: 8, right: 8, top: 3, bottom: 3 })
              .borderRadius(9)
              .border({ width: 1, color: this.themePal().line })
          }
        }
      }
      .width('100%')
      .padding({ left: 16, right: 16, bottom: 14 })
    }
    .width('100%')
    .height(100)
    .opacity(this.themeVersion >= 0 ? 1 : 1)
  }
}
