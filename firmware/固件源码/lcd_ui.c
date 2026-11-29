/**
 * lcd_ui.c —— 2.4 寸屏中文界面（横屏 320x240，硬件 SPI）
 *
 * 字体：标签/状态 18x18 粗体（cn_font18.h），数值 16x16 ASCII（细体）
 * 布局：
 *   标题栏 0..26   「校园建筑健康监测」
 *   左列 x=8    ：倾角A / 倾角B / 裂缝
 *   右列 x=168  ：振动 / 温度 / 湿度
 *   底部 166..238：状态框 | 秒 | 传感状态（三段互不重叠）
 */
#include "lcd_ui.h"
#include "lcd.h"
#include "cn_font18.h"
#include <stdio.h>
#include <string.h>

#define SCR_W 320
#define SCR_H 240

#define C_BG      0xFFFF
#define C_BAR     0x0A10
#define C_WHITE   0xFFFF
#define C_DARK    0x0000
#define C_LABEL   0x5AEB
#define C_OK      0x05E0
#define C_WARN    0xFD20
#define C_ALARM   0xF800

static unsigned short g_buf18[18 * 18];

static char g_last_t1[16] = "", g_last_t2[16] = "";
static char g_last_crack[16] = "", g_last_vib[16] = "";
static char g_last_temp[16]  = "", g_last_humi[16] = "";
static char g_last_sec[16]   = "";
static int  g_last_level = -1;
static int  g_first = 1;

static void draw_ascii(int x, int y, const char *s, unsigned short fg, unsigned short bg)
{
    lcd_show_string((unsigned short)x, (unsigned short)y,
                    (const unsigned char *)s, fg, bg, 16, 0);
}

static const cn_glyph18_t *find_glyph18(const unsigned char *p)
{
    unsigned int i;
    for (i = 0; i < CN_FONT18_COUNT; i++) {
        if (g_cn_font18[i].Index[0] == p[0] &&
            g_cn_font18[i].Index[1] == p[1] &&
            g_cn_font18[i].Index[2] == p[2]) {
            return &g_cn_font18[i];
        }
    }
    return 0;
}

static void draw_cn_char18(int x, int y, const unsigned char *p,
                           unsigned short fg, unsigned short bg)
{
    const cn_glyph18_t *g = find_glyph18(p);
    int row, col;

    if (g == 0) {
        return;
    }
    for (row = 0; row < 18; row++) {
        unsigned char b0 = g->Msk[row * 3 + 0];
        unsigned char b1 = g->Msk[row * 3 + 1];
        unsigned char b2 = g->Msk[row * 3 + 2];
        for (col = 0; col < 18; col++) {
            int bit;
            if (col < 8) {
                bit = (b0 >> (7 - col)) & 1;
            } else if (col < 16) {
                bit = (b1 >> (15 - col)) & 1;
            } else {
                bit = (b2 >> (23 - col)) & 1;
            }
            g_buf18[row * 18 + col] = bit ? fg : bg;
        }
    }
    lcd_show_picture((unsigned short)x, (unsigned short)y, 18, 18,
                     (const unsigned char *)g_buf18);
}

static void draw_cn18(int x, int y, const char *s, unsigned short fg, unsigned short bg)
{
    const unsigned char *p = (const unsigned char *)s;
    int cx = x;

    while (*p) {
        if ((*p & 0x80) == 0) {
            char tmp[2] = { (char)*p, 0 };
            draw_ascii(cx, y + 1, tmp, fg, bg);
            cx += 8;
            p += 1;
        } else if ((*p & 0xF0) == 0xE0) {
            draw_cn_char18(cx, y, p, fg, bg);
            p += 3;
            cx += 18;
        } else {
            p += 1;
        }
    }
}

static void level_style(int level, unsigned short *fg, const char **txt)
{
    switch (level) {
    case 3: *fg = C_ALARM; *txt = "紧急"; break;
    case 2: *fg = C_ALARM; *txt = "预警"; break;
    case 1: *fg = C_WARN;  *txt = "关注"; break;
    default:*fg = C_OK;    *txt = "正常"; break;
    }
}

static void field(int x, int y, int w, const char *val, char *last, unsigned short fg)
{
    if (strcmp(val, last) == 0) {
        return;
    }
    lcd_fill((unsigned short)x, (unsigned short)(y - 2),
             (unsigned short)(x + w), (unsigned short)(y + 18), C_BG);
    draw_ascii(x, y, val, fg, C_BG);
    snprintf(last, 16, "%s", val);
}

int lcd_ui_init(void)
{
    unsigned int ret;

    ret = lcd_init(3);
    printf("[ui] lcd_init ret=%u\r\n", ret);

    lcd_fill(0, 0, SCR_W - 1, SCR_H - 1, C_BG);
    lcd_fill(0, 0, SCR_W - 1, 26, C_BAR);
    draw_cn18(8, 3, "校园建筑健康监测", C_WHITE, C_BAR);

    /* 左列 */
    draw_cn18(8, 34, "倾角A", C_DARK, C_BG);
    draw_cn18(8, 86, "倾角B", C_DARK, C_BG);
    draw_cn18(8, 138, "裂缝", C_DARK, C_BG);

    /* 右列 */
    draw_cn18(168, 34, "振动", C_DARK, C_BG);
    draw_cn18(168, 86, "温度", C_DARK, C_BG);
    draw_cn18(168, 138, "湿度", C_DARK, C_BG);

    /* 单位 */
    draw_ascii(60, 56, "deg", C_LABEL, C_BG);
    draw_ascii(60, 108, "deg", C_LABEL, C_BG);
    draw_ascii(60, 160, "mm", C_LABEL, C_BG);
    draw_ascii(224, 56, "g", C_LABEL, C_BG);
    draw_ascii(220, 108, "C", C_DARK, C_BG);
    draw_ascii(212, 160, "%RH", C_LABEL, C_BG);

    lcd_fill(0, 180, SCR_W - 1, 181, C_LABEL);

    /* 底部三段：状态框(8..92) | 秒(108..) | 传感(172..) */
    draw_cn18(136, 190, "秒", C_DARK, C_BG);

    printf("[ui] 18px frame ready\r\n");
    return (ret == 0) ? 0 : -1;
}

void lcd_ui_update(const float tilt[UI_TILT_MAX], int tilt_cnt,
                   float vib, float crack, float temp, float humi,
                   int level, int sec, int mpu_ok, int adc_ok)
{
    unsigned short fg;
    const char *txt;
    char buf[20];

    level_style(level, &fg, &txt);

    if (tilt_cnt > 0) {
        snprintf(buf, sizeof(buf), "%.2f", (double)tilt[0]);
    } else {
        snprintf(buf, sizeof(buf), "--");
    }
    field(8, 56, 48, buf, g_last_t1, C_DARK);

    if (tilt_cnt > 1) {
        snprintf(buf, sizeof(buf), "%.2f", (double)tilt[1]);
    } else {
        snprintf(buf, sizeof(buf), "--");
    }
    field(8, 108, 48, buf, g_last_t2, C_DARK);

    snprintf(buf, sizeof(buf), "%.2f", (double)crack);
    field(8, 160, 48, buf, g_last_crack, C_DARK);

    snprintf(buf, sizeof(buf), "%.3f", (double)vib);
    field(168, 56, 52, buf, g_last_vib, C_DARK);

    snprintf(buf, sizeof(buf), "%.1f", (double)temp);
    field(168, 108, 48, buf, g_last_temp, C_DARK);

    snprintf(buf, sizeof(buf), "%.1f", (double)humi);
    field(168, 160, 40, buf, g_last_humi, C_DARK);

    /* 秒数：放在 108 之后，避免和状态框(8..92)重叠 */
    snprintf(buf, sizeof(buf), "%d", sec);
    field(104, 192, 30, buf, g_last_sec, C_DARK);

    /* 状态框 */
    if (level != g_last_level) {
        lcd_fill(6, 184, 94, 226, C_BG);
        lcd_draw_rectangle(8, 186, 92, 224, fg);
        lcd_draw_rectangle(9, 187, 91, 223, fg);
        draw_cn18(24, 194, txt, fg, C_BG);
        g_last_level = level;
    }

    if (g_first) {
        draw_cn18(172, 193, mpu_ok ? "传感正常" : "传感未接",
                  mpu_ok ? C_OK : C_LABEL, C_BG);
        (void)adc_ok;
        g_first = 0;
    }
}
