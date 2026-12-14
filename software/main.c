#include "sys.h"
#include <am-graphics.h>

/* ============================================================
 * 输入来源选择：SW15=0 键盘，SW15=1 串口。
 * 只执行当前来源的字符，另一路持续排空，不混合命令。
 * 切换来源会丢弃未提交命令，并打印新的提示符。
 * 输出通过 putch 同时进入 VGA 与 UART。
 * ============================================================ */
int main(void)
{
    int uart_mode;

    uart_init();
    /* 串口重启只复位 CPU，DDR 显示可能保留上一应用的状态。
     * 先排空/关闭旧图形模式，再建立当前终端画面。 */
    bool text_ready=am_graphics_end();
    vga_init();
    uart_mode=console_uart_selected();
    console_set_color(CONSOLE_CYAN);
    putstr("RV32IM MyOS\n");
    if(!text_ready) putstr("DDR display stop timeout; reset the board.\n");
    console_set_color(CONSOLE_WHITE);
    putstr("Type ls for commands; man COMMAND for help.\n");
    putstr("SW15: 0=keyboard, 1=UART; serial 115200 8O1\n");
    putstr(uart_mode ? "Input: UART\n" : "Input: keyboard\n");
    putstr("BTND: replay MyOS opening (JTAG pack)\n");
    line_editor_begin();

    for (;;) {
        boot_button_poll();
        uint8_t serial_byte=0;
        int serial_valid=uart_try_get(&serial_byte);
        int keyboard_event=get_key_event();
        int selected=console_uart_selected();
        uint32_t errors=uart_get_errors();
        int event;

        /* 错误可能意味着输入缺字节，丢弃整条未完成命令。
         * 只报告硬件错误位，不把部分损坏输入继续当命令执行。 */
        if (errors != 0u) {
            uart_clear_errors(errors);
            uart_discard_rx();
            serial_keys_reset();
            console_set_color(CONSOLE_RED);
            putstr("\nUART error (bits parity/frame/overflow/zero-key): ");
            print_uint32(errors);
            putstr("; line discarded\n");
            line_editor_begin();
            continue;
        }

        if (selected != uart_mode) {
            uart_mode=selected;
            serial_keys_reset();
            uart_discard_rx();
            putstr(uart_mode ? "\nInput: UART\n" : "\nInput: keyboard\n");
            line_editor_begin();
            continue;
        }

        if(uart_mode) {
            if(!serial_valid) continue;
            event=serial_key_event(serial_byte,*(volatile uint32_t *)TIMER_LOW_ADDR);
        } else event=keyboard_event;
        if(line_editor_feed(event)) {
            shell_execute(line_editor_text());
            line_editor_begin();
        }
    }
}
