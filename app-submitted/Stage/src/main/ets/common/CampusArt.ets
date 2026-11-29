/**
 * 建筑类型图标 —— Canvas 绘制的教学楼/寝室楼/餐厅/图书馆图形
 *
 * 页面背景已统一改为真实校园照片（见 PhotoBackdrop.ets）。
 * 本文件当前只使用 BuildingGlyph；CampusPanorama / BuildingScene 为早期
 * 插画方案，已停用，保留代码不影响当前页面。
 */

import { Palette } from './Palette';

const TWO_PI: number = Math.PI * 2;

// ---------------- 基础绘制 ----------------

function circle(ctx: CanvasRenderingContext2D, x: number, y: number, r: number): void {
  ctx.beginPath();
  ctx.arc(x, y, r, 0, TWO_PI);
  ctx.closePath();
}

function windowGrid(ctx: CanvasRenderingContext2D, x: number, y: number, cols: number, rows: number,
  gapX: number, gapY: number, ww: number, wh: number, color: string): void {
  ctx.fillStyle = color;
  for (let r = 0; r < rows; r++) {
    for (let c = 0; c < cols; c++) {
      ctx.fillRect(x + c * gapX, y + r * gapY, ww, wh);
    }
  }
}

function tree(ctx: CanvasRenderingContext2D, x: number, base: number, r: number, color: string): void {
  ctx.fillStyle = '#12352F';
  ctx.fillRect(x - Math.max(1, r * 0.10), base - r * 1.15, Math.max(2, r * 0.20), r * 1.15);
  ctx.fillStyle = color;
  circle(ctx, x, base - r * 1.15, r);
  ctx.fill();
  circle(ctx, x - r * 0.62, base - r * 0.88, r * 0.68);
  ctx.fill();
  circle(ctx, x + r * 0.62, base - r * 0.90, r * 0.62);
  ctx.fill();
}

function hill(ctx: CanvasRenderingContext2D, w: number, h: number, y: number, color: string): void {
  ctx.beginPath();
  ctx.moveTo(0, y);
  ctx.quadraticCurveTo(w * 0.18, y - h * 0.10, w * 0.36, y - h * 0.02);
  ctx.quadraticCurveTo(w * 0.55, y - h * 0.13, w * 0.72, y - h * 0.03);
  ctx.quadraticCurveTo(w * 0.88, y - h * 0.08, w, y - h * 0.01);
  ctx.lineTo(w, h);
  ctx.lineTo(0, h);
  ctx.closePath();
  ctx.fillStyle = color;
  ctx.fill();
}

function sky(ctx: CanvasRenderingContext2D, w: number, h: number): void {
  const g: CanvasGradient = ctx.createLinearGradient(0, 0, 0, h);
  g.addColorStop(0, '#081827');
  g.addColorStop(0.55, '#12344D');
  g.addColorStop(1, '#0B1B2B');
  ctx.fillStyle = g;
  ctx.fillRect(0, 0, w, h);

  // 星点
  const stars: number[] = [
    0.06, 0.18, 0.12, 0.10, 0.18, 0.26, 0.25, 0.14, 0.31, 0.22,
    0.38, 0.09, 0.44, 0.19, 0.52, 0.12, 0.58, 0.27, 0.64, 0.16,
    0.71, 0.08, 0.77, 0.21, 0.90, 0.12, 0.95, 0.25, 0.86, 0.30
  ];
  ctx.fillStyle = '#DFF7EC';
  for (let i = 0; i < stars.length; i += 2) {
    ctx.globalAlpha = 0.30 + (i % 3) * 0.14;
    circle(ctx, w * stars[i], h * stars[i + 1], 0.9);
    ctx.fill();
  }
  ctx.globalAlpha = 1;

  // 月亮 + 光晕
  const mx: number = w * 0.84;
  const my: number = h * 0.20;
  const mr: number = Math.max(4, h * 0.040);
  ctx.fillStyle = '#E8FFF7';
  ctx.globalAlpha = 0.08;
  circle(ctx, mx, my, mr * 2.6);
  ctx.fill();
  ctx.globalAlpha = 0.14;
  circle(ctx, mx, my, mr * 1.7);
  ctx.fill();
  ctx.globalAlpha = 1;
  ctx.fillStyle = '#DFF7EC';
  circle(ctx, mx, my, mr);
  ctx.fill();
}

function ground(ctx: CanvasRenderingContext2D, w: number, h: number, base: number): void {
  ctx.fillStyle = '#091722';
  ctx.fillRect(0, base, w, h - base);
  ctx.fillStyle = '#143044';
  ctx.fillRect(0, base, w, Math.max(1, h * 0.008));
  ctx.fillStyle = '#1B4056';
  ctx.globalAlpha = 0.55;
  ctx.fillRect(w * 0.04, base + h * 0.035, w * 0.92, Math.max(1, h * 0.006));
  ctx.globalAlpha = 1;
}

function lamp(ctx: CanvasRenderingContext2D, x: number, base: number, h: number): void {
  ctx.fillStyle = '#2A4C60';
  ctx.fillRect(x, base - h * 0.10, 1.2, h * 0.10);
  ctx.fillStyle = '#F5B301';
  ctx.globalAlpha = 0.85;
  circle(ctx, x + 0.6, base - h * 0.105, 1.5);
  ctx.fill();
  ctx.globalAlpha = 0.10;
  circle(ctx, x + 0.6, base - h * 0.105, 4);
  ctx.fill();
  ctx.globalAlpha = 1;
}

// ---------------- 教学楼 ----------------

function teaching(ctx: CanvasRenderingContext2D, w: number, h: number, base: number): void {
  const bw: number = w * 0.215;
  const bh: number = h * 0.325;
  const bx: number = w * 0.265;
  const by: number = base - bh;

  ctx.fillStyle = '#183F58';
  ctx.fillRect(bx, by, bw, bh);
  ctx.strokeStyle = '#2B5C78';
  ctx.lineWidth = 0.8;
  ctx.strokeRect(bx, by, bw, bh);

  // 屋顶
  ctx.fillStyle = '#23536F';
  ctx.fillRect(bx - w * 0.006, by - h * 0.014, bw + w * 0.012, h * 0.014);

  // 窗户 3 行 x 6 列
  windowGrid(ctx, bx + bw * 0.07, by + bh * 0.16, 6, 3, bw * 0.145, bh * 0.235,
    bw * 0.075, bh * 0.105, '#7FE3C0');
  ctx.globalAlpha = 0.35;
  windowGrid(ctx, bx + bw * 0.07, by + bh * 0.16, 6, 3, bw * 0.145, bh * 0.235,
    bw * 0.075, bh * 0.105, '#DFF7EC');
  ctx.globalAlpha = 1;

  // 中央塔楼
  const tw: number = w * 0.072;
  const th: number = h * 0.475;
  const tx: number = bx + bw / 2 - tw / 2;
  const ty: number = base - th;
  ctx.fillStyle = '#1B4661';
  ctx.fillRect(tx, ty, tw, th);
  ctx.strokeStyle = '#356A87';
  ctx.strokeRect(tx, ty, tw, th);

  // 塔楼窗户
  windowGrid(ctx, tx + tw * 0.22, ty + th * 0.30, 2, 2, tw * 0.42, th * 0.20,
    tw * 0.18, th * 0.075, '#F5B301');
  ctx.globalAlpha = 0.55;
  windowGrid(ctx, tx + tw * 0.22, ty + th * 0.30, 2, 2, tw * 0.42, th * 0.20,
    tw * 0.18, th * 0.075, '#FFF0C2');
  ctx.globalAlpha = 1;

  // 钟面
  ctx.fillStyle = '#DFF7EC';
  circle(ctx, tx + tw / 2, ty + th * 0.13, Math.max(2.4, w * 0.010));
  ctx.fill();
  ctx.strokeStyle = '#0B1B2B';
  ctx.lineWidth = 0.9;
  ctx.beginPath();
  ctx.moveTo(tx + tw / 2, ty + th * 0.13);
  ctx.lineTo(tx + tw / 2, ty + th * 0.09);
  ctx.moveTo(tx + tw / 2, ty + th * 0.13);
  ctx.lineTo(tx + tw / 2 + tw * 0.12, ty + th * 0.13);
  ctx.stroke();

  // 塔顶与旗杆
  ctx.fillStyle = '#23536F';
  ctx.beginPath();
  ctx.moveTo(tx - w * 0.008, ty);
  ctx.lineTo(tx + tw / 2, ty - h * 0.055);
  ctx.lineTo(tx + tw + w * 0.008, ty);
  ctx.closePath();
  ctx.fill();
  ctx.strokeStyle = '#5E8AA5';
  ctx.beginPath();
  ctx.moveTo(tx + tw / 2, ty - h * 0.055);
  ctx.lineTo(tx + tw / 2, ty - h * 0.105);
  ctx.stroke();
  ctx.fillStyle = '#E84026';
  ctx.beginPath();
  ctx.moveTo(tx + tw / 2, ty - h * 0.105);
  ctx.lineTo(tx + tw / 2 + w * 0.020, ty - h * 0.092);
  ctx.lineTo(tx + tw / 2, ty - h * 0.078);
  ctx.closePath();
  ctx.fill();

  // 入口
  ctx.fillStyle = '#F5B301';
  ctx.globalAlpha = 0.75;
  ctx.fillRect(bx + bw * 0.44, base - bh * 0.14, bw * 0.12, bh * 0.14);
  ctx.globalAlpha = 1;
}

// ---------------- 寝室楼 ----------------

function dorm(ctx: CanvasRenderingContext2D, w: number, h: number, base: number): void {
  const bw: number = w * 0.125;
  const bh: number = h * 0.315;
  const bx: number = w * 0.085;
  const by: number = base - bh;

  ctx.fillStyle = '#153A51';
  ctx.fillRect(bx, by, bw, bh);
  ctx.strokeStyle = '#2A5672';
  ctx.lineWidth = 0.8;
  ctx.strokeRect(bx, by, bw, bh);

  ctx.fillStyle = '#204C66';
  ctx.fillRect(bx - w * 0.005, by - h * 0.012, bw + w * 0.010, h * 0.012);

  // 屋顶水箱
  ctx.fillStyle = '#2A5672';
  ctx.fillRect(bx + bw * 0.58, by - h * 0.040, bw * 0.22, h * 0.028);

  // 窗户 4 行 x 3 列
  for (let r = 0; r < 4; r++) {
    for (let c = 0; c < 3; c++) {
      const warm: boolean = (r + c) % 4 === 0;
      ctx.fillStyle = warm ? '#F5B301' : '#6FD6B4';
      ctx.globalAlpha = warm ? 0.85 : 0.55;
      ctx.fillRect(bx + bw * (0.10 + c * 0.28), by + bh * (0.10 + r * 0.21),
        bw * 0.17, bh * 0.095);
      ctx.globalAlpha = 1;
    }
  }

  // 阳台横线
  ctx.strokeStyle = '#3B6B86';
  ctx.lineWidth = 0.8;
  for (let r = 1; r < 4; r++) {
    ctx.beginPath();
    ctx.moveTo(bx + bw * 0.05, by + bh * (0.10 + r * 0.21) - bh * 0.035);
    ctx.lineTo(bx + bw * 0.95, by + bh * (0.10 + r * 0.21) - bh * 0.035);
    ctx.stroke();
  }
}

// ---------------- 图书馆 ----------------

function library(ctx: CanvasRenderingContext2D, w: number, h: number, base: number): void {
  const bw: number = w * 0.175;
  const bh: number = h * 0.265;
  const bx: number = w * 0.535;
  const by: number = base - bh;

  ctx.fillStyle = '#163F59';
  ctx.fillRect(bx, by, bw, bh);
  ctx.strokeStyle = '#2C5A76';
  ctx.lineWidth = 0.8;
  ctx.strokeRect(bx, by, bw, bh);

  // 山花
  ctx.fillStyle = '#1E4C68';
  ctx.beginPath();
  ctx.moveTo(bx - w * 0.010, by);
  ctx.lineTo(bx + bw / 2, by - h * 0.075);
  ctx.lineTo(bx + bw + w * 0.010, by);
  ctx.closePath();
  ctx.fill();
  ctx.strokeStyle = '#3E728E';
  ctx.stroke();

  // 山花圆窗
  ctx.fillStyle = '#DFF7EC';
  circle(ctx, bx + bw / 2, by - h * 0.028, Math.max(1.6, w * 0.007));
  ctx.fill();

  // 柱廊
  const colCount: number = 5;
  for (let i = 0; i < colCount; i++) {
    const cx: number = bx + bw * (0.10 + i * 0.20);
    ctx.fillStyle = '#2B5C78';
    ctx.fillRect(cx, by + bh * 0.10, Math.max(1.5, bw * 0.035), bh * 0.70);
    ctx.fillStyle = '#3E728E';
    ctx.fillRect(cx - bw * 0.012, by + bh * 0.08, Math.max(2, bw * 0.06), bh * 0.035);
  }

  // 台阶
  ctx.fillStyle = '#23506A';
  ctx.fillRect(bx - w * 0.012, base - h * 0.030, bw + w * 0.024, h * 0.012);
  ctx.fillStyle = '#1B445D';
  ctx.fillRect(bx - w * 0.020, base - h * 0.018, bw + w * 0.040, h * 0.018);

  // 门厅暖光
  ctx.fillStyle = '#F5B301';
  ctx.globalAlpha = 0.75;
  ctx.fillRect(bx + bw * 0.42, by + bh * 0.42, bw * 0.16, bh * 0.46);
  ctx.globalAlpha = 1;
}

// ---------------- 餐厅 ----------------

function canteen(ctx: CanvasRenderingContext2D, w: number, h: number, base: number): void {
  const bw: number = w * 0.155;
  const bh: number = h * 0.195;
  const bx: number = w * 0.755;
  const by: number = base - bh;

  ctx.fillStyle = '#173D55';
  ctx.fillRect(bx, by, bw, bh);
  ctx.strokeStyle = '#2C5A76';
  ctx.lineWidth = 0.8;
  ctx.strokeRect(bx, by, bw, bh);

  // 弧形屋顶
  ctx.fillStyle = '#22506B';
  ctx.beginPath();
  ctx.moveTo(bx - w * 0.010, by);
  ctx.quadraticCurveTo(bx + bw / 2, by - h * 0.105, bx + bw + w * 0.010, by);
  ctx.closePath();
  ctx.fill();
  ctx.strokeStyle = '#3E728E';
  ctx.stroke();

  // 窗户
  windowGrid(ctx, bx + bw * 0.09, by + bh * 0.28, 4, 1, bw * 0.22, bh * 0.2,
    bw * 0.14, bh * 0.30, '#F5B301');
  ctx.globalAlpha = 0.45;
  windowGrid(ctx, bx + bw * 0.09, by + bh * 0.28, 4, 1, bw * 0.22, bh * 0.2,
    bw * 0.14, bh * 0.30, '#FFF0C2');
  ctx.globalAlpha = 1;

  // 雨棚条纹
  ctx.fillStyle = '#E84026';
  ctx.globalAlpha = 0.55;
  for (let i = 0; i < 4; i++) {
    ctx.fillRect(bx + bw * (0.12 + i * 0.22), by + bh * 0.68, bw * 0.10, bh * 0.08);
  }
  ctx.globalAlpha = 1;

  // 门
  ctx.fillStyle = '#DFF7EC';
  ctx.globalAlpha = 0.65;
  ctx.fillRect(bx + bw * 0.44, base - bh * 0.38, bw * 0.12, bh * 0.38);
  ctx.globalAlpha = 1;
}

// ---------------- 首页校园全景 ----------------

@Component
export struct CampusPanorama {
  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);

  private draw(): void {
    const ctx: CanvasRenderingContext2D = this.ctx;
    const w: number = ctx.width;
    const h: number = ctx.height;
    if (w <= 0 || h <= 0) {
      return;
    }
    ctx.clearRect(0, 0, w, h);
    sky(ctx, w, h);

    const base: number = h * 0.86;
    hill(ctx, w, h, h * 0.64, '#0E2A3E');
    hill(ctx, w, h, h * 0.71, '#123448');

    // 远景剪影
    ctx.fillStyle = '#0D2638';
    ctx.fillRect(w * 0.02, h * 0.52, w * 0.10, h * 0.34);
    ctx.fillRect(w * 0.93, h * 0.56, w * 0.07, h * 0.30);

    dorm(ctx, w, h, base);
    teaching(ctx, w, h, base);
    library(ctx, w, h, base);
    canteen(ctx, w, h, base);

    // 树木与路灯
    tree(ctx, w * 0.045, base, h * 0.060, '#1B4A44');
    tree(ctx, w * 0.485, base, h * 0.052, '#1E5149');
    tree(ctx, w * 0.725, base, h * 0.045, '#1B4A44');
    tree(ctx, w * 0.945, base, h * 0.055, '#1E5149');
    lamp(ctx, w * 0.235, base, h);
    lamp(ctx, w * 0.515, base, h);
    lamp(ctx, w * 0.835, base, h);

    ground(ctx, w, h, base);

    // 底部压暗，保证叠字可读
    const scrim: CanvasGradient = ctx.createLinearGradient(0, h * 0.50, 0, h);
    scrim.addColorStop(0, 'rgba(11,27,43,0)');
    scrim.addColorStop(0.55, 'rgba(11,27,43,0.35)');
    scrim.addColorStop(1, 'rgba(11,27,43,0.96)');
    ctx.fillStyle = scrim;
    ctx.fillRect(0, h * 0.50, w, h * 0.50);
  }

  build() {
    Canvas(this.ctx)
      .width('100%')
      .height('100%')
      .onReady(() => {
        this.draw();
      })
  }
}

// ---------------- 建筑类型图标 ----------------

@Component
export struct BuildingGlyph {
  @Prop category: string = '教学楼';
  @Prop tint: string = '#3D7EFF';
  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);

  private draw(): void {
    const ctx: CanvasRenderingContext2D = this.ctx;
    const w: number = ctx.width;
    const h: number = ctx.height;
    if (w <= 0 || h <= 0) {
      return;
    }
    ctx.clearRect(0, 0, w, h);
    const s: number = Math.min(w, h) / 46;
    ctx.save();
    ctx.scale(s, s);

    const tint: string = this.tint;
    const base: number = 40;
    ctx.strokeStyle = tint;
    ctx.fillStyle = tint;
    ctx.lineWidth = 1.3;
    ctx.lineJoin = 'round';
    ctx.lineCap = 'round';

    if (this.category === '寝室楼') {
      // 主体
      ctx.globalAlpha = 0.16;
      ctx.fillRect(11, 10, 24, 28);
      ctx.globalAlpha = 1;
      ctx.strokeRect(11, 10, 24, 28);
      // 屋顶
      ctx.beginPath();
      ctx.moveTo(9, 10);
      ctx.lineTo(23, 5);
      ctx.lineTo(37, 10);
      ctx.stroke();
      // 窗户 3 x 4
      ctx.globalAlpha = 0.55;
      for (let r = 0; r < 4; r++) {
        for (let c = 0; c < 3; c++) {
          ctx.fillRect(14 + c * 7, 14 + r * 5.5, 4, 3);
        }
      }
      ctx.globalAlpha = 1;
      // 阳台
      ctx.globalAlpha = 0.55;
      for (let r = 1; r < 4; r++) {
        ctx.beginPath();
        ctx.moveTo(12.5, 13.5 + r * 5.5);
        ctx.lineTo(33.5, 13.5 + r * 5.5);
        ctx.stroke();
      }
      ctx.globalAlpha = 1;
      // 门
      ctx.globalAlpha = 0.85;
      ctx.fillRect(21, 32, 4, 6);
      ctx.globalAlpha = 1;
    } else if (this.category === '餐厅') {
      // 主体
      ctx.globalAlpha = 0.16;
      ctx.fillRect(8, 20, 30, 17);
      ctx.globalAlpha = 1;
      ctx.strokeRect(8, 20, 30, 17);
      // 弧形屋顶
      ctx.beginPath();
      ctx.moveTo(6, 20);
      ctx.quadraticCurveTo(23, 7, 40, 20);
      ctx.stroke();
      ctx.globalAlpha = 0.12;
      ctx.beginPath();
      ctx.moveTo(6, 20);
      ctx.quadraticCurveTo(23, 7, 40, 20);
      ctx.closePath();
      ctx.fill();
      ctx.globalAlpha = 1;
      // 窗户
      ctx.globalAlpha = 0.55;
      for (let i = 0; i < 4; i++) {
        ctx.fillRect(11 + i * 6.5, 24, 4, 4);
      }
      ctx.globalAlpha = 1;
      // 雨棚
      ctx.globalAlpha = 0.8;
      for (let i = 0; i < 3; i++) {
        ctx.fillRect(12 + i * 8, 30, 4, 2);
      }
      ctx.globalAlpha = 1;
      // 门
      ctx.globalAlpha = 0.9;
      ctx.fillRect(21, 31, 4, 6);
      ctx.globalAlpha = 1;
    } else if (this.category === '图书馆') {
      // 主体
      ctx.globalAlpha = 0.16;
      ctx.fillRect(8, 19, 30, 18);
      ctx.globalAlpha = 1;
      ctx.strokeRect(8, 19, 30, 18);
      // 山花
      ctx.beginPath();
      ctx.moveTo(6, 19);
      ctx.lineTo(23, 9);
      ctx.lineTo(40, 19);
      ctx.stroke();
      // 圆窗
      ctx.globalAlpha = 0.8;
      circle(ctx, 23, 15.5, 1.8);
      ctx.fill();
      ctx.globalAlpha = 1;
      // 柱廊
      for (let i = 0; i < 5; i++) {
        const x: number = 10.5 + i * 6.2;
        ctx.beginPath();
        ctx.moveTo(x, 21);
        ctx.lineTo(x, 34);
        ctx.stroke();
      }
      // 台阶
      ctx.globalAlpha = 0.55;
      ctx.fillRect(7, 35, 32, 2);
      ctx.globalAlpha = 1;
      // 门
      ctx.globalAlpha = 0.9;
      ctx.fillRect(21, 29, 4, 7);
      ctx.globalAlpha = 1;
    } else {
      // 教学楼：主楼 + 钟塔
      ctx.globalAlpha = 0.16;
      ctx.fillRect(7, 19, 32, 19);
      ctx.globalAlpha = 1;
      ctx.strokeRect(7, 19, 32, 19);
      // 主楼窗户
      ctx.globalAlpha = 0.50;
      for (let r = 0; r < 2; r++) {
        for (let c = 0; c < 5; c++) {
          ctx.fillRect(10 + c * 5.8, 23 + r * 5.5, 3.4, 3);
        }
      }
      ctx.globalAlpha = 1;
      // 钟塔
      ctx.globalAlpha = 0.20;
      ctx.fillRect(19, 8, 8, 30);
      ctx.globalAlpha = 1;
      ctx.strokeRect(19, 8, 8, 30);
      // 塔顶
      ctx.beginPath();
      ctx.moveTo(17.5, 8);
      ctx.lineTo(23, 3);
      ctx.lineTo(28.5, 8);
      ctx.stroke();
      // 钟面
      ctx.globalAlpha = 0.9;
      circle(ctx, 23, 13, 2.2);
      ctx.fill();
      ctx.globalAlpha = 1;
      // 塔窗
      ctx.globalAlpha = 0.55;
      ctx.fillRect(21.4, 18, 3.2, 3);
      ctx.fillRect(21.4, 24, 3.2, 3);
      ctx.globalAlpha = 1;
      // 门
      ctx.globalAlpha = 0.9;
      ctx.fillRect(21, 32, 4, 6);
      ctx.globalAlpha = 1;
    }

    // 地面线
    ctx.globalAlpha = 0.35;
    ctx.beginPath();
    ctx.moveTo(4, 40);
    ctx.lineTo(42, 40);
    ctx.stroke();
    ctx.globalAlpha = 1;

    ctx.restore();
  }

  build() {
    Canvas(this.ctx)
      .width('100%')
      .height('100%')
      .onReady(() => {
        this.draw();
      })
  }
}

// ---------------- 建筑详情横幅 ----------------

@Component
export struct BuildingScene {
  @Prop category: string = '教学楼';
  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);

  private bigTeaching(ctx: CanvasRenderingContext2D, w: number, h: number, base: number): void {
    const bw: number = w * 0.30;
    const bh: number = h * 0.46;
    const bx: number = w * 0.40;
    const by: number = base - bh;
    ctx.fillStyle = '#1B4661';
    ctx.fillRect(bx, by, bw, bh);
    ctx.strokeStyle = '#3E728E';
    ctx.lineWidth = 1;
    ctx.strokeRect(bx, by, bw, bh);
    windowGrid(ctx, bx + bw * 0.08, by + bh * 0.18, 5, 3, bw * 0.17, bh * 0.22,
      bw * 0.09, bh * 0.10, '#7FE3C0');
    const tw: number = w * 0.09;
    const th: number = h * 0.66;
    const tx: number = bx + bw / 2 - tw / 2;
    const ty: number = base - th;
    ctx.fillStyle = '#22506B';
    ctx.fillRect(tx, ty, tw, th);
    ctx.strokeStyle = '#4C86A3';
    ctx.strokeRect(tx, ty, tw, th);
    windowGrid(ctx, tx + tw * 0.24, ty + th * 0.30, 2, 2, tw * 0.40, th * 0.18,
      tw * 0.18, th * 0.07, '#F5B301');
    ctx.fillStyle = '#DFF7EC';
    circle(ctx, tx + tw / 2, ty + th * 0.14, Math.max(3, w * 0.012));
    ctx.fill();
    ctx.fillStyle = '#2B5C78';
    ctx.beginPath();
    ctx.moveTo(tx - w * 0.012, ty);
    ctx.lineTo(tx + tw / 2, ty - h * 0.10);
    ctx.lineTo(tx + tw + w * 0.012, ty);
    ctx.closePath();
    ctx.fill();
    ctx.fillStyle = '#F5B301';
    ctx.globalAlpha = 0.8;
    ctx.fillRect(bx + bw * 0.44, base - bh * 0.16, bw * 0.12, bh * 0.16);
    ctx.globalAlpha = 1;
  }

  private bigDorm(ctx: CanvasRenderingContext2D, w: number, h: number, base: number): void {
    const bw: number = w * 0.24;
    const bh: number = h * 0.58;
    const bx: number = w * 0.43;
    const by: number = base - bh;
    ctx.fillStyle = '#1A455F';
    ctx.fillRect(bx, by, bw, bh);
    ctx.strokeStyle = '#3E728E';
    ctx.lineWidth = 1;
    ctx.strokeRect(bx, by, bw, bh);
    for (let r = 0; r < 4; r++) {
      for (let c = 0; c < 3; c++) {
        const warm: boolean = (r + c) % 4 === 0;
        ctx.fillStyle = warm ? '#F5B301' : '#7FE3C0';
        ctx.globalAlpha = warm ? 0.9 : 0.60;
        ctx.fillRect(bx + bw * (0.12 + c * 0.28), by + bh * (0.10 + r * 0.21),
          bw * 0.16, bh * 0.09);
        ctx.globalAlpha = 1;
      }
    }
    ctx.strokeStyle = '#4C86A3';
    for (let r = 1; r < 4; r++) {
      ctx.beginPath();
      ctx.moveTo(bx + bw * 0.06, by + bh * (0.10 + r * 0.21) - bh * 0.03);
      ctx.lineTo(bx + bw * 0.94, by + bh * (0.10 + r * 0.21) - bh * 0.03);
      ctx.stroke();
    }
  }

  private bigLibrary(ctx: CanvasRenderingContext2D, w: number, h: number, base: number): void {
    const bw: number = w * 0.30;
    const bh: number = h * 0.42;
    const bx: number = w * 0.40;
    const by: number = base - bh;
    ctx.fillStyle = '#1B4661';
    ctx.fillRect(bx, by, bw, bh);
    ctx.strokeStyle = '#3E728E';
    ctx.lineWidth = 1;
    ctx.strokeRect(bx, by, bw, bh);
    ctx.fillStyle = '#255571';
    ctx.beginPath();
    ctx.moveTo(bx - w * 0.02, by);
    ctx.lineTo(bx + bw / 2, by - h * 0.14);
    ctx.lineTo(bx + bw + w * 0.02, by);
    ctx.closePath();
    ctx.fill();
    ctx.strokeStyle = '#4C86A3';
    ctx.stroke();
    for (let i = 0; i < 5; i++) {
      const cx: number = bx + bw * (0.10 + i * 0.20);
      ctx.fillStyle = '#2B5C78';
      ctx.fillRect(cx, by + bh * 0.12, Math.max(2, bw * 0.04), bh * 0.68);
    }
    ctx.fillStyle = '#F5B301';
    ctx.globalAlpha = 0.85;
    ctx.fillRect(bx + bw * 0.43, by + bh * 0.45, bw * 0.14, bh * 0.40);
    ctx.globalAlpha = 1;
    ctx.fillStyle = '#255571';
    ctx.fillRect(bx - w * 0.02, base - h * 0.05, bw + w * 0.04, h * 0.02);
  }

  private bigCanteen(ctx: CanvasRenderingContext2D, w: number, h: number, base: number): void {
    const bw: number = w * 0.30;
    const bh: number = h * 0.36;
    const bx: number = w * 0.40;
    const by: number = base - bh;
    ctx.fillStyle = '#1B4661';
    ctx.fillRect(bx, by, bw, bh);
    ctx.strokeStyle = '#3E728E';
    ctx.lineWidth = 1;
    ctx.strokeRect(bx, by, bw, bh);
    ctx.fillStyle = '#255571';
    ctx.beginPath();
    ctx.moveTo(bx - w * 0.02, by);
    ctx.quadraticCurveTo(bx + bw / 2, by - h * 0.22, bx + bw + w * 0.02, by);
    ctx.closePath();
    ctx.fill();
    ctx.strokeStyle = '#4C86A3';
    ctx.stroke();
    for (let i = 0; i < 4; i++) {
      ctx.fillStyle = '#F5B301';
      ctx.globalAlpha = 0.75;
      ctx.fillRect(bx + bw * (0.10 + i * 0.22), by + bh * 0.30, bw * 0.13, bh * 0.20);
      ctx.globalAlpha = 1;
    }
    ctx.fillStyle = '#E84026';
    ctx.globalAlpha = 0.55;
    for (let i = 0; i < 4; i++) {
      ctx.fillRect(bx + bw * (0.12 + i * 0.22), by + bh * 0.68, bw * 0.10, bh * 0.07);
    }
    ctx.globalAlpha = 1;
  }

  private draw(): void {
    const ctx: CanvasRenderingContext2D = this.ctx;
    const w: number = ctx.width;
    const h: number = ctx.height;
    if (w <= 0 || h <= 0) {
      return;
    }
    ctx.clearRect(0, 0, w, h);
    sky(ctx, w, h);
    const base: number = h * 0.88;
    hill(ctx, w, h, h * 0.60, '#0E2A3E');
    hill(ctx, w, h, h * 0.70, '#123448');

    // 背景楼群
    ctx.fillStyle = '#0D2638';
    ctx.fillRect(w * 0.06, h * 0.46, w * 0.12, h * 0.42);
    ctx.fillRect(w * 0.20, h * 0.55, w * 0.10, h * 0.33);
    ctx.fillRect(w * 0.82, h * 0.50, w * 0.12, h * 0.38);

    if (this.category === '寝室楼') {
      this.bigDorm(ctx, w, h, base);
    } else if (this.category === '餐厅') {
      this.bigCanteen(ctx, w, h, base);
    } else if (this.category === '图书馆') {
      this.bigLibrary(ctx, w, h, base);
    } else {
      this.bigTeaching(ctx, w, h, base);
    }

    tree(ctx, w * 0.30, base, h * 0.10, '#1B4A44');
    tree(ctx, w * 0.76, base, h * 0.09, '#1E5149');
    tree(ctx, w * 0.90, base, h * 0.07, '#1B4A44');
    lamp(ctx, w * 0.22, base, h);
    lamp(ctx, w * 0.80, base, h);
    ground(ctx, w, h, base);

    const scrim: CanvasGradient = ctx.createLinearGradient(0, 0, w * 0.62, 0);
    scrim.addColorStop(0, 'rgba(11,27,43,0.92)');
    scrim.addColorStop(0.55, 'rgba(11,27,43,0.55)');
    scrim.addColorStop(1, 'rgba(11,27,43,0)');
    ctx.fillStyle = scrim;
    ctx.fillRect(0, 0, w * 0.62, h);
  }

  build() {
    Canvas(this.ctx)
      .width('100%')
      .height('100%')
      .onReady(() => {
        this.draw();
      })
  }
}
