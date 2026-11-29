/**
 * lcd_ui.h —— 2.4 寸屏界面（3 倾角 + 裂缝 + 温湿度）
 */
#ifndef LCD_UI_H
#define LCD_UI_H

#define UI_TILT_MAX 3

int lcd_ui_init(void);

void lcd_ui_update(const float tilt[UI_TILT_MAX], int tilt_cnt,
                   float vib, float crack, float temp, float humi,
                   int level, int sec, int mpu_ok, int adc_ok);

#endif
