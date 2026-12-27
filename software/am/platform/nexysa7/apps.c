/* 软件模块 | apps.c | 管理 AM 应用调用 */
#include "nexysa7.h"
#include "sys.h"
#include "cache.h"
#include "ddr_video.h"
#include <am-graphics.h>

enum { BENCH_COUNTERS = 9 };
static uint32_t bench_previous[BENCH_COUNTERS];

static bool bench_has_counters(void)
{
#ifdef AM_HOST_TEST
    return false;
#else
    return (*(volatile const uint32_t *)(DDR_VIDEO_BASE+0x44u)&128u)!=0u;
#endif
}

static void bench_read(uint32_t sample[BENCH_COUNTERS])
{
    volatile const uint32_t *video=(volatile const uint32_t *)DDR_VIDEO_BASE;
    for(unsigned i=0;i<5;++i) sample[i]=video[0x54u/4u+i];
    for(unsigned i=0;i<4;++i) sample[5+i]=cache_register(0x10u+4u*i);
}

bool am_bench_live_begin(void)
{
    if(!bench_has_counters()) return false;
    bench_read(bench_previous);
    putstr("Live counters: delta per work interval. DDR cache excludes BRAM.\n");
    return true;
}

static void bench_value(const char *name,uint32_t value)
{
    putstr(name);print_uint32(value);
}

void am_bench_live_progress(unsigned done,unsigned total)
{
    uint32_t delta[BENCH_COUNTERS];
    bench_read(delta);
    for(unsigned i=0;i<BENCH_COUNTERS;++i) delta[i]-=bench_previous[i];
    bench_value("RUN ",done);bench_value("/",total);
    bench_value("  CLK ",delta[0]);bench_value("  INST ",delta[1]);
    bench_value("  MEMWAIT ",delta[2]);bench_value("  MWAIT ",delta[3]);
    bench_value("  REDIR ",delta[4]);putch('\n');
    bench_value("DDR  D HIT ",delta[5]);bench_value(" MISS ",delta[6]);
    bench_value("  I HIT ",delta[7]);bench_value(" MISS ",delta[8]);putch('\n');
    bench_read(bench_previous);
}

/* ============================================================
 * 终端内的应用调用：保存字符画面及状态，返回后恢复同一终端。
 * 共享地址空间、同步函数调用；不冒充进程、系统调用或 ELF 加载器。
 * ============================================================ */
void am_launch_typing(void)
{
    console_app_save(); am_platform_begin();
    int result=am_typing_game(true);
    bool stopped=am_platform_end();
    console_app_restore();
    if(!stopped) putstr("Graphics stop timeout; terminal state saved, reset the board.\n");
    else if(result!=0) putstr("Graphics error; terminal restored.\n");
    else putstr("Typing game finished; terminal restored.\n");
}
int am_launch_typing_desktop(void)
{
    am_platform_begin();
    int result=am_typing_game(false);
    bool stopped=am_platform_end();
    return stopped && result==0;
}
void am_launch_benchmark(unsigned int runs)
{
    am_platform_begin();
    console_set_color(CONSOLE_CYAN);
    putstr("\n=============== CPU BENCHMARK ===============\n");
    console_set_color(CONSOLE_WHITE);
    putstr("Test         : Dhrystone C 2.2\n");
    putstr("CPU          : RV32IM / 50 MHz\n");
    putstr("Build        : GCC "); putstr(__VERSION__); putstr(" / -O1\n");
    putstr("Iterations   : "); print_uint32(runs); putch('\n');
    if(!bench_has_counters())
        putstr("Hardware counters unavailable on this bitstream.\n");
    putstr("---------------------------------------------\n");
    (void)am_dhrystone(runs);
    console_set_color(CONSOLE_CYAN);
    putstr("=============================================\n");
    console_set_color(CONSOLE_WHITE);
    am_platform_end();
}
void am_show_info(void)
{
    AM_GPU_CONFIG_T gpu;
    AM_TIMER_UPTIME_T timer;
    am_platform_begin();
    ioe_read(AM_GPU_CONFIG,&gpu); ioe_read(AM_TIMER_UPTIME,&timer);
    putstr("AM: TRM + polling IOE; RV32IM / ILP32\n");
    putstr("GPU: "); print_int(gpu.width); putch('x'); print_int(gpu.height);
    if(am_graphics_is_ddr()) putstr(", RGB444 / 4096 colors / 3 DDR buffers\n");
    else putstr(", 16 programmable RGB444 colors / BRAM fallback\n");
    putstr("Input: PS/2 events or SW15 UART letters/digits/Esc\n");
    putstr("Timer: 64-bit microseconds; CTE/VME/MPE unavailable\n");
    am_platform_end();
}
