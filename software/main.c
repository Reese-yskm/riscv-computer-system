#include "sys.h"
#define CMD_SIZE 64

static char cmd_buf[CMD_SIZE];
static unsigned int cmd_len;

/* ============================================================
 * 输入来源选择：SW15=0 键盘，SW15=1 串口。
 * 只执行当前来源的字符，另一路持续排空，不混合命令。
 * 切换来源会丢弃未提交命令，并打印新的提示符。
 * 输出通过 putch 同时进入 VGA 与 UART。
 * ============================================================ */
int main(void)
{
    int uart_mode;
    int ignore_lf=0;

    uart_init();
    vga_init();
    uart_mode=console_uart_selected();
    console_set_color(CONSOLE_CYAN);
    putstr("RV32IM MyOS\n");
    console_set_color(CONSOLE_WHITE);
    putstr("Type ls for commands; man COMMAND for help.\n");
    putstr("SW15: 0=keyboard, 1=UART; serial 115200 8O1\n");
    putstr(uart_mode ? "Input: UART\n" : "Input: keyboard\n");
    shell_prompt();
    cmd_len=0;

    for (;;) {
        uint8_t serial_byte=0;
        int serial_valid=uart_try_get(&serial_byte);
        char keyboard_ch=get_key();
        int selected=console_uart_selected();
        uint32_t errors=uart_get_errors();
        char ch;

        /* 错误可能意味着输入缺字节，丢弃整条未完成命令。
         * 只报告硬件错误位，不把部分损坏输入继续当命令执行。 */
        if (errors != 0u) {
            uart_clear_errors(errors);
            uart_discard_rx();
            ignore_lf=0;
            cmd_len=0;
            console_set_color(CONSOLE_RED);
            putstr("\nUART error (bits parity/frame/overflow/zero-key): ");
            print_uint32(errors);
            putstr("; line discarded\n");
            shell_prompt();
            continue;
        }

        if (selected != uart_mode) {
            uart_mode=selected;
            cmd_len=0;
            ignore_lf=0;
            uart_discard_rx();
            putstr(uart_mode ? "\nInput: UART\n" : "\nInput: keyboard\n");
            shell_prompt();
            continue;
        }

        if (uart_mode) {
            if (!serial_valid) continue;
            ch=(char)serial_byte;
            /* 串口工具可能发送 CR、LF 或 CRLF，CRLF 只执行一次。 */
            if (ch=='\n' && ignore_lf) { ignore_lf=0; continue; }
            ignore_lf=(ch=='\r');
            if ((uint8_t)ch==127u) ch='\b';
        } else {
            ch=keyboard_ch;
            if (!ch) continue;
        }

        if (ch=='\r' || ch=='\n') {
            cmd_buf[cmd_len]='\0';
            putch('\n');
            shell_execute(cmd_buf);
            cmd_len=0;
            shell_prompt();
        } else if (ch=='\b') {
            if (cmd_len) { --cmd_len; putch('\b'); }
        } else if (ch>=32 && ch<=126 && cmd_len<CMD_SIZE-1) {
            cmd_buf[cmd_len++]=ch;
            putch(ch);
        }
    }
}
