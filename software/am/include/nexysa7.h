/* 软件模块 | nexysa7.h | 定义开发板接口 */
#ifndef AM_NEXYSA7_H
#define AM_NEXYSA7_H
#include <am.h>

/* ============================================================
 * 本板平台接口：应用通过 AM 读设备，不散落 MMIO 地址。
 * 字符终端与像素显存独立；DDR 与原显存后端保持同一应用接口。
 * ============================================================ */
#define AM_GPU_WIDTH 640
#define AM_GPU_HEIGHT 480
#define AM_GPU_BASE 0x00700000u
#define AM_GPU_FB_BASE 0x00800000u
#define AM_GPU_PIXELS (640u*480u)
#define AM_GPU_MODE (AM_GPU_BASE+0x00u)
#define AM_GPU_FRAME (AM_GPU_BASE+0x10u)
#define AM_GPU_PALETTE (AM_GPU_BASE+0x40u)
void am_platform_begin(void);
bool am_platform_end(void);
void am_gpu_probe(void);
void am_gpu_config(AM_GPU_CONFIG_T *config);
bool am_gpu_ready(void);
void am_gpu_mode(int enabled);
int __am_gpu_init(void);
void am_gpu_reset(void);
void am_gpu_draw(const AM_GPU_FBDRAW_T *draw);
void am_heap_reset(void);
int am_typing_game(bool choose_speed);
int am_dhrystone(unsigned int runs);
void am_launch_typing(void);
void am_launch_benchmark(unsigned int runs);
void am_show_info(void);
#endif
