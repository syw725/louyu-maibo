/**
 * 底部导航图标 —— Canvas 线条图形
 *
 *  - monitor：监测屏 + 心跳线
 *  - alarm：警铃
 *  - stats：柱状图
 *  - profile：人像
 *
 * 不使用单个汉字，激活态由外层薄荷色底 + 深色线条表示。
 */

@Component
export struct TabGlyph {
  @Prop kind: string = 'monitor';
  @Prop tint: string = '#8FA3B5';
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
    const s: number = Math.min(w, h) / 24;
    ctx.save();
    ctx.scale(s, s);

    ctx.strokeStyle = this.tint;
    ctx.fillStyle = this.tint;
    ctx.lineWidth = 1.7;
    ctx.lineCap = 'round';
    ctx.lineJoin = 'round';

    if (this.kind === 'alarm') {
      // 警铃
      ctx.beginPath();
      ctx.moveTo(6.2, 16.2);
      ctx.quadraticCurveTo(7.8, 15.2, 7.8, 11.2);
      ctx.quadraticCurveTo(7.8, 6.6, 12, 6.6);
      ctx.quadraticCurveTo(16.2, 6.6, 16.2, 11.2);
      ctx.quadraticCurveTo(16.2, 15.2, 17.8, 16.2);
      ctx.closePath();
      ctx.stroke();
      ctx.beginPath();
      ctx.moveTo(5.2, 16.2);
      ctx.lineTo(18.8, 16.2);
      ctx.stroke();
      ctx.beginPath();
      ctx.arc(12, 19.1, 1.5, 0, Math.PI);
      ctx.stroke();
      ctx.beginPath();
      ctx.moveTo(12, 4.2);
      ctx.lineTo(12, 5.6);
      ctx.stroke();
    } else if (this.kind === 'stats') {
      // 柱状图
      ctx.lineWidth = 2.5;
      ctx.beginPath();
      ctx.moveTo(5.6, 19.2);
      ctx.lineTo(5.6, 13.4);
      ctx.stroke();
      ctx.beginPath();
      ctx.moveTo(12, 19.2);
      ctx.lineTo(12, 7.6);
      ctx.stroke();
      ctx.beginPath();
      ctx.moveTo(18.4, 19.2);
      ctx.lineTo(18.4, 10.6);
      ctx.stroke();
      ctx.lineWidth = 1.2;
      ctx.beginPath();
      ctx.moveTo(3.2, 21.2);
      ctx.lineTo(20.8, 21.2);
      ctx.stroke();
    } else if (this.kind === 'profile') {
      // 人像
      ctx.beginPath();
      ctx.arc(12, 8.2, 3.5, 0, Math.PI * 2);
      ctx.stroke();
      ctx.beginPath();
      ctx.moveTo(5.2, 20.2);
      ctx.quadraticCurveTo(5.2, 14.2, 12, 14.2);
      ctx.quadraticCurveTo(18.8, 14.2, 18.8, 20.2);
      ctx.stroke();
    } else {
      // 监测屏 + 心跳线
      ctx.strokeRect(4.2, 4.6, 15.6, 12.2);
      ctx.beginPath();
      ctx.moveTo(6.2, 11.4);
      ctx.lineTo(8.6, 11.4);
      ctx.lineTo(10.1, 8.2);
      ctx.lineTo(12.2, 14.4);
      ctx.lineTo(14.0, 10.6);
      ctx.lineTo(18.0, 10.6);
      ctx.stroke();
      ctx.beginPath();
      ctx.moveTo(12, 16.8);
      ctx.lineTo(12, 19.4);
      ctx.stroke();
      ctx.beginPath();
      ctx.moveTo(8.6, 20.6);
      ctx.lineTo(15.4, 20.6);
      ctx.stroke();
    }

    ctx.restore();
  }

  build() {
    Canvas(this.ctx)
      .width(20)
      .height(20)
      .onReady(() => {
        this.draw();
      })
  }
}
