#ifndef AM_GRAPHICS_EXTENSIONS_H
#define AM_GRAPHICS_EXTENSIONS_H
#include <am.h>

/* 项目的显示切换/HUD 扩展，不冒充标准 AM 寄存器。
 * 应用不包含板级 MMIO 地址；像素绘图仍走 AM_GPU_FBDRAW。
 * 将来更换显示后端或增加其他平台，只替换这些扩展的实现。 */
/* prepare 选择 DDR/原显存并准备后台；show/sync 等待帧边界确认。
 * 正常 end 确认 DDR 停止后才返回，供终端恢复使用。 */
bool am_graphics_prepare(void);
/* 一次准备三槽的初始底色，完成之前保留字符终端。 */
bool am_graphics_prepare_color(uint32_t rgb);
bool am_graphics_show(void);
bool am_graphics_end(void);
bool am_graphics_ok(void);
bool am_graphics_is_ddr(void);
/* Complete replacement of a viewport. Call once per source row (2x output)
 * before show; ordinary HUD drawing must stay outside the viewport rows. */
/* Incremental RGB444 2x span shared by all frame slots. */
void am_graphics_native_span(int x,int y,const uint16_t *rgb444,unsigned count);
void am_graphics_patch_row(int x,int y,const uint16_t *rgb444,unsigned count);
void am_graphics_scene_row(int x,int y,const uint16_t *rgb444,unsigned count);
void am_graphics_text(int x,int y,const char *text,uint32_t fg,uint32_t bg);
#endif
