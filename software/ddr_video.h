/* 软件模块 | ddr_video.h | 定义帧槽和显示控制接口 */
#ifndef DDR_VIDEO_H
#define DDR_VIDEO_H

#include <stdint.h>

/* ============================================================
 * 进阶显示接口：AM 平台层已接入 DDR，字符终端保持独立。
 * 默认显存位于 DDR 顶部 16 MiB 不可缓存区，可直接访问。
 * 三个帧槽在帧边界提交，CPU 只应绘制当前未显示/未提交的帧。
 * 当前源码由 AM 管理帧角色；现有两份 mem 尚未重新编译更新。
 * ============================================================ */
#define DDR_MEMORY_BASE  0x80000000u
#define DDR_MEMORY_BYTES 0x08000000u
#define DDR_VIDEO_BASE   0x00900000u
#define DDR_VIDEO_WIDTH  800u
#define DDR_VIDEO_HEIGHT 600u
#define DDR_VIDEO_STRIDE 2048u
#define DDR_VIDEO_FRAME_BYTES 0x0012c000u
#define DDR_VIDEO_SLOT_BYTES  0x00140000u
#define DDR_VIDEO_DEFAULT_FB  0x87000000u

static inline uint32_t ddr_video_status(void)
{
    return *(volatile uint32_t *)(DDR_VIDEO_BASE + 0x14u);
}

/* 返回 0 表示尚未校准或上次配置未确认；返回 1 表示已发出请求。
 * 模式在下一帧边界生效，通过 status 的 pending/active 位查询。
 * 调用者只应传入 DDR 内、2048 字节对齐且可容纳完整帧的地址。 */
static inline int ddr_video_configure(uint32_t framebuffer, int enable)
{
    uint32_t status = ddr_video_status();
    if ((status & 2u) || (enable && !(status & 1u))) return 0;
    if (enable && ((framebuffer & 2047u) || framebuffer < DDR_MEMORY_BASE ||
                   framebuffer > 0x87ed4000u)) return 0;
    *(volatile uint32_t *)(DDR_VIDEO_BASE + 0x28u) = 0u;
    *(volatile uint32_t *)(DDR_VIDEO_BASE + 0x10u) = framebuffer;
    __asm__ volatile ("fence rw,rw" ::: "memory");
    *(volatile uint32_t *)DDR_VIDEO_BASE = enable ? 1u : 0u;
    return 1;
}

static inline int ddr_video_set_buffer(unsigned slot, uint32_t framebuffer)
{
    if (slot > 2u || (framebuffer & 2047u) || framebuffer < DDR_MEMORY_BASE ||
        framebuffer > 0x87ed4000u) return 0;
    unsigned offset = slot == 0u ? 0x10u : slot == 1u ? 0x20u : 0x24u;
    *(volatile uint32_t *)(DDR_VIDEO_BASE + offset) = framebuffer;
    return 1;
}

/* 发出异步换帧请求。返回 1 不表示已显示，需查询 pending/front_slot。
 * 使用过程中不要写前台帧，也不要写已提交但尚未显示的帧。 */
static inline int ddr_video_present(unsigned slot)
{
    uint32_t status = ddr_video_status();
    if (slot > 2u || !(status & 1u) || (status & 2u) || !(status & 4u)) return 0;
    __asm__ volatile ("fence rw,rw" ::: "memory");
    *(volatile uint32_t *)(DDR_VIDEO_BASE + 0x28u) = slot;
    *(volatile uint32_t *)(DDR_VIDEO_BASE + 0x2cu) = 1u;
    return 1;
}

static inline unsigned ddr_video_front_slot(void)
{
    return *(volatile uint32_t *)(DDR_VIDEO_BASE + 0x34u);
}

/* 0RGB444：每个 16 位像素低 12 位有效；固定跨度包含行尾空隙。
 * 坐标必须由调用者保证在 800×600 内；切勿按连续 1600 字节行写入。 */
static inline void ddr_video_pixel(uint32_t framebuffer, unsigned x,
                                   unsigned y, uint16_t rgb444)
{
    *(volatile uint16_t *)(uintptr_t)(framebuffer + y * DDR_VIDEO_STRIDE + x * 2u)
        = rgb444 & 0x0fffu;
}

#endif
