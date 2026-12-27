/* 软件模块 | trm.c | 提供 AM 运行环境 */
#include <am.h>
#include "nexysa7.h"
#include "sys.h"
#include <am-graphics.h>

/* ============================================================
 * AM TRM 复用 MyOS 的 putch 与启动代码，不再定义第二个 main。
 * halt 仍是不可返回的诊断停止；应用正常退出必须 return。
 * 堆位于静态数据之后、保留栈之前，每次应用调用重新初始化。
 * ============================================================ */
extern char _end[], _stack_bottom[];
Area heap={ .start=_end, .end=_stack_bottom };
void halt(int code)
{
    putstr("AM halted: "); print_int(code); putch('\n');
    while((*(volatile uint32_t *)UART_STATUS_ADDR & UART_STATUS_TX_IDLE)==0u) { }
#ifdef __riscv
    __asm__ volatile("mv a0,%0; ebreak" :: "r"(code) : "a0","memory");
#else
    __builtin_trap();
#endif
    for(;;) { }
}
void am_platform_begin(void) { keyboard_reset_state(); am_heap_reset(); (void)ioe_init(); }
bool am_platform_end(void)
{
    bool stopped=am_graphics_end();
    uart_discard_rx(); serial_keys_reset(); keyboard_reset_state();
    *(volatile uint32_t *)KEY_HEAD_ADDR=*(volatile uint32_t *)KEY_TAIL_ADDR;
    return stopped;
}
