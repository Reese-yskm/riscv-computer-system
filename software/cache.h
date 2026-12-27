/* 软件模块 | cache.h | 定义缓存维护接口 */
#ifndef SOC_CACHE_H
#define SOC_CACHE_H

#include <stdint.h>

/* ============================================================
 * DDR I/D Cache 控制：各 4 KiB、32 字节行，D-Cache 写直达。
 * 只有 DDR 低 112 MiB 的数据访问建立缓存，BRAM/MMIO 不缓存。
 * 高 16 MiB 的显存/共享缓冲直接访问，不建立额外地址别名。
 * 本头文件尚未编译进当前 mem，也不提供操作系统或多核一致性。
 * ============================================================ */
#define SOC_CACHE_CONTROL 0x00a00000u
#define SOC_DDR_CACHED_BASE 0x80000000u
#define SOC_DDR_UNCACHED_BASE 0x87000000u

static inline uint32_t cache_register(unsigned offset)
{
    return *(volatile uint32_t *)(SOC_CACHE_CONTROL + offset);
}

/* 使用标准编码，让原 rv32im 汇编目标也可生成本 CPU 新增的 FENCE.I。
 * CPU 等待先前写确认、失效 I-Cache、丢弃预取并从下一条重新取指。 */
static inline void cache_fence_i(void)
{
    __asm__ volatile (".word 0x0000100f" ::: "memory");
}

/* 外部设备写入可缓存区后调用。写直达无脏数据，不需要 clean/writeback。
 * 调用者必须先确认外部写已完成；本函数不会等待外设的 DMA 完成。 */
static inline void cache_invalidate_data(void)
{
    __asm__ volatile ("fence rw,rw" ::: "memory");
    *(volatile uint32_t *)(SOC_CACHE_CONTROL + 4u) = 1u;
    __asm__ volatile ("" ::: "memory");
}

static inline void cache_set_enabled(int data_enabled, int instruction_enabled)
{
    *(volatile uint32_t *)SOC_CACHE_CONTROL =
        (data_enabled ? 1u : 0u) | (instruction_enabled ? 2u : 0u);
    cache_fence_i();
}

#endif
