/**
 * 视觉规范 —— 全 App 统一取色
 *
 * 概念：建筑体检中心 · 浅色报告纸
 * 白色卡片 + 淡蓝灰底 + 状态色；紧急使用浅红底 + 红边强调。
 */

export class Palette {
  // 文字
  static readonly ink: string = '#0F2233';
  static readonly ink2: string = '#1B3346';
  static readonly ink3: string = '#28455C';
  static readonly inkLine: string = '#C9D8E4';

  // 表面
  static readonly paper: string = '#F3F7FA';
  static readonly card: string = '#FFFFFF';
  static readonly text: string = '#12232F';
  static readonly muted: string = '#647788';
  static readonly faint: string = '#93A4B2';
  static readonly line: string = '#E4ECF2';
  static readonly soft: string = '#F5F9FC';

  // 状态色
  static readonly mint: string = '#12A97C';
  static readonly mintSoft: string = '#E7F8F1';
  static readonly amber: string = '#D99A00';
  static readonly amberSoft: string = '#FFF7E0';
  static readonly orange: string = '#EF6C1F';
  static readonly orangeSoft: string = '#FFF1E7';
  static readonly red: string = '#DC3A24';
  static readonly redSoft: string = '#FDEDEA';
  static readonly blue: string = '#2F6FED';
  static readonly blueSoft: string = '#EAF1FF';
  static readonly purple: string = '#7B5CE0';
  static readonly purpleSoft: string = '#F2EDFF';
}
