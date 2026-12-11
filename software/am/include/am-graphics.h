#ifndef AM_GRAPHICS_EXTENSIONS_H
#define AM_GRAPHICS_EXTENSIONS_H
#include <am.h>

/* 项目的显示切换/HUD 扩展，不冒充标准 AM 寄存器。
 * 应用不包含板级 MMIO 地址；像素绘图仍走 AM_GPU_FBDRAW。
 * 将来更换显示后端或增加其他平台，只替换这些扩展的实现。 */
void am_graphics_prepare(void);
void am_graphics_show(void);
void am_graphics_end(void);
void am_graphics_text(int x,int y,const char *text,uint32_t fg,uint32_t bg);
#endif
