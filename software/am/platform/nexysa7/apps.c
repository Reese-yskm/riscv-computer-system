#include "nexysa7.h"
#include "sys.h"

/* ============================================================
 * 终端内的应用调用：保存字符画面及状态，返回后恢复同一终端。
 * 共享地址空间、同步函数调用；不冒充进程、系统调用或 ELF 加载器。
 * ============================================================ */
void am_launch_typing(void)
{
    console_app_save(); am_platform_begin();
    (void)am_typing_game();
    am_platform_end(); console_app_restore();
    putstr("Typing game finished; terminal restored.\n");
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
    putstr(", 16 programmable RGB444 colors\n");
    putstr("Input: PS/2 events or SW15 UART letters/digits/Esc\n");
    putstr("Timer: 64-bit microseconds; CTE/VME/MPE unavailable\n");
    am_platform_end();
}
