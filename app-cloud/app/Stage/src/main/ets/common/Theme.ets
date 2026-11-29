/**
 * 动态主题 —— 浅色（默认）/ 深色（夜班值守）
 *
 * 页面内统一通过 pal() 取色，切换深色时 bump AppStorage.themeVer 触发全量重渲染。
 * 归属：B
 */

export class Pal {
  // 文字
  ink: string = '#0F2233';
  ink2: string = '#1B3346';
  ink3: string = '#28455C';
  inkLine: string = '#C9D8E4';

  // 表面
  paper: string = '#F3F7FA';
  card: string = '#FFFFFF';
  text: string = '#12232F';
  muted: string = '#647788';
  faint: string = '#93A4B2';
  line: string = '#E4ECF2';
  soft: string = '#F5F9FC';

  // 状态色
  mint: string = '#12A97C';
  mintSoft: string = '#E7F8F1';
  amber: string = '#D99A00';
  amberSoft: string = '#FFF7E0';
  orange: string = '#EF6C1F';
  orangeSoft: string = '#FFF1E7';
  red: string = '#DC3A24';
  redSoft: string = '#FDEDEA';
  blue: string = '#2F6FED';
  blueSoft: string = '#EAF1FF';
  purple: string = '#7B5CE0';
  purpleSoft: string = '#F2EDFF';

  // 照片头图上的文字
  onPhoto: string = '#0F2233';
  onPhotoSub: string = '#41586B';
}

function lightPal(): Pal {
  const p: Pal = new Pal();
  return p;
}

function darkPal(): Pal {
  const p: Pal = new Pal();
  p.ink = '#F4F6F8';
  p.ink2 = '#E5E9ED';
  p.ink3 = '#D2D8DE';
  p.inkLine = '#454545';

  p.paper = '#000000';
  p.card = '#000000';
  p.text = '#F2F4F6';
  p.muted = '#B8C0C8';
  p.faint = '#9AA4AE';
  p.line = '#303030';
  p.soft = '#1A1A1A';

  p.mint = '#2CC98F';
  p.mintSoft = '#1A1A1A';
  p.amber = '#F0B429';
  p.amberSoft = '#1A1A1A';
  p.orange = '#FF8A45';
  p.orangeSoft = '#1A1A1A';
  p.red = '#FF5C43';
  p.redSoft = '#1A1A1A';
  p.blue = '#5A8CFF';
  p.blueSoft = '#1A1A1A';
  p.purple = '#9B7CF0';
  p.purpleSoft = '#1A1A1A';

  p.onPhoto = '#FFFFFF';
  p.onPhotoSub = '#D0D6DC';
  return p;
}

export class Theme {
  private static cur: Pal = lightPal();
  private static dark: boolean = false;

  static P(): Pal {
    return Theme.cur;
  }

  static isDark(): boolean {
    return Theme.dark;
  }

  static setDark(on: boolean): void {
    Theme.dark = on;
    Theme.cur = on ? darkPal() : lightPal();
    const v: number = AppStorage.get<number>('themeVer') ?? 0;
    AppStorage.setOrCreate('themeVer', v + 1);
  }
}

/** 页面内取色入口 */
export function pal(): Pal {
  return Theme.P();
}
