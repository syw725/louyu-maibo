/**
 * 真实校园照片资源映射
 *
 * 图片来自 Pexels（免费使用），经裁切压缩后随包内置：
 *  - campus   校园航拍（首页）
 *  - campus2  秋日校园航拍（我的）
 *  - teaching 教学楼（预警/建筑详情/测点）
 *  - teaching2 现代教学楼
 *  - library  红砖图书馆（建筑详情）
 *  - library2 图书馆广场（统计）
 *  - dorm     学生宿舍
 *  - canteen  校园餐厅
 */

import { Theme } from './Theme';

export function photoOf(kind: string): Resource {
  if (kind === 'teaching') {
    return $r('app.media.bg_teaching');
  }
  if (kind === 'teaching2') {
    return $r('app.media.bg_teaching2');
  }
  if (kind === 'library') {
    return $r('app.media.bg_library');
  }
  if (kind === 'library2') {
    return $r('app.media.bg_library2');
  }
  if (kind === 'dorm') {
    return $r('app.media.bg_dorm');
  }
  if (kind === 'canteen') {
    return $r('app.media.bg_canteen');
  }
  if (kind === 'campus2') {
    return $r('app.media.bg_campus2');
  }
  return $r('app.media.bg_campus');
}

/** 当前是否深色主题（组件内用，随 themeVer 触发重渲染） */
export function ThemeIsDark(): boolean {
  return Theme.isDark();
}

/**
 * 整页照片背景
 *
 * 用法：放在页面根 Stack 的最底层，照片低透明度铺满整页，
 * 上面再叠一层纸色渐变，保证深色文字与白色卡片可读。
 */
@Component
export struct PhotoBackdrop {
  @StorageProp('themeVer') tv: number = 0;
  @Prop kind: string = 'campus';

  /** 读 tv 建立 themeVer 观察依赖：深色切换时本组件必须重渲染 */
  private isDark(): boolean {
    return this.tv >= 0 && ThemeIsDark();
  }

  build() {
    Stack() {
      Image(photoOf(this.kind))
        .width('100%')
        .height('100%')
        .objectFit(ImageFit.Cover)
        .opacity(this.isDark() ? 0.30 : 0.52)

      // 纸色渐变蒙层：顶部稍透，底部更实，文字始终清晰
      Column()
        .width('100%')
        .height('100%')
        .linearGradient({
          angle: 180,
          colors: this.isDark()
            ? [['rgba(0,0,0,0.94)', 0.0], ['rgba(0,0,0,0.96)', 0.52], ['rgba(0,0,0,0.98)', 1.0]]
            : [['rgba(247,249,251,0.52)', 0.0], ['rgba(247,249,251,0.64)', 0.52], ['rgba(247,249,251,0.78)', 1.0]]
        })
    }
    .width('100%')
    .height('100%')
  }
}
