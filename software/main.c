#include "sys.h"
#define CMD_SIZE 64

static char cmd_buf[CMD_SIZE];
static unsigned int cmd_len;

static void execute_cmd(const char *cmd)
{
    if (my_strcmp(cmd, "hello") == 0) {
        putstr("Hello World!\n");
    } else if (my_strcmp(cmd, "time") == 0) {
        /* Assumes timer low word is at TIMER_BASE+0; verify timer_device.v. */
        volatile const uint32_t *timer=(volatile const uint32_t *)TIMER_LOW_ADDR;
        putstr("Time(us, low32): ");
        print_uint32(*timer);
        putch('\n');
    } else if (my_strncmp(cmd, "fib ", 4) == 0) {
        int n=my_atoi(cmd+4);
        if (n<0 || n>46) putstr("Usage: fib 0..46\n");
        else { putstr("fib("); print_int(n); putstr(") = ");
               print_int(calc_fib(n)); putch('\n'); }
    } else if (my_strcmp(cmd, "crypt") == 0) {
        uart_crypto_demo();
    } else if (my_strcmp(cmd, "uart") == 0) {
        uint32_t levels=uart_get_levels();
        putstr("UART: 115200 8O1, polling, no flow control\nRX queued: ");
        print_uint32(levels & 0x7fu);
        putstr(", TX queued: ");
        print_uint32((levels >> 8) & 0x7fu);
        putch('\n');
    } else if (cmd[0] != '\0') {
        putstr("Unknown Command\n");
    }
}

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
    putstr("RV32IM MyOS\nCommands: hello, time, fib N, uart, crypt\n");
    putstr("SW15: 0=keyboard, 1=UART; serial 115200 8O1\n");
    putstr(uart_mode ? "Input: UART\nMyOS > " : "Input: keyboard\nMyOS > ");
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
            putstr("\nUART error (bits parity/frame/overflow/zero-key): ");
            print_uint32(errors);
            putstr("; line discarded\nMyOS > ");
            continue;
        }

        if (selected != uart_mode) {
            uart_mode=selected;
            cmd_len=0;
            ignore_lf=0;
            uart_discard_rx();
            putstr(uart_mode ? "\nInput: UART\nMyOS > "
                            : "\nInput: keyboard\nMyOS > ");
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
            execute_cmd(cmd_buf);
            cmd_len=0;
            putstr("MyOS > ");
        } else if (ch=='\b') {
            if (cmd_len) { --cmd_len; putch('\b'); }
        } else if (ch>=32 && ch<=126 && cmd_len<CMD_SIZE-1) {
            cmd_buf[cmd_len++]=ch;
            putch(ch);
        }
    }
}
