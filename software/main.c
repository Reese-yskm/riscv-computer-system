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
    } else if (cmd[0] != '\0') {
        putstr("Unknown Command\n");
    }
}

int main(void)
{
    vga_init();
    putstr("RV32I MyOS\nCommands: hello, time, fib N\nMyOS > ");
    cmd_len=0;
    for (;;) {
        char ch=get_key();
        if (!ch) continue;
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
