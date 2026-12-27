/* 软件模块 | shell.c | 解析终端命令并分发应用 */
#include "sys.h"
#include "am_apps.h"
#include "eval.h"

/* ============================================================
 * 简短命令解释器：命令名称、手册和执行入口共享一张表。
 * ls 列出内置命令，不访问文件系统；man 显示静态使用说明。
 * echo 输出参数文本，包含数字、内部空格和符号，不做计算、
 * 引号解释、变量展开、重定向或命令替换。
 * 输入编辑由 editor.c 处理；AM 应用通过命令同步调用并返回。
 * ============================================================ */

typedef void (*command_handler)(const char *args);
typedef struct {
    const char *name;
    const char *usage;
    const char *description;
    const char *example;
    const char *result;
    command_handler run;
} command_entry;

static void cmd_about(const char *args);
static void cmd_boot(const char *args);
static void cmd_ls(const char *args);
static void cmd_man(const char *args);
static void cmd_echo(const char *args);
static void cmd_hello(const char *args);
static void cmd_time(const char *args);
static void cmd_fib(const char *args);
static void cmd_uart(const char *args);
static void cmd_crypt(const char *args);
static void cmd_maze(const char *args);
static void cmd_type(const char *args);
static void cmd_bench(const char *args);
static void cmd_amtest(const char *args);
static void cmd_eval(const char *args);
static void cmd_mario(const char *args);

static const command_entry commands[] = {
    {"about", "about", "Show MyOS and live board information.",
     "about", "CPU, DDR, display and uptime.", cmd_about},
    {"amtest", "amtest", "Show AM platform and device capabilities.",
     "amtest", "TRM/IOE, GPU, input and timer configuration.", cmd_amtest},
    {"bench", "bench [RUNS]", "Dhrystone; 100..1000000 runs, default 10000.",
     "bench 10000", "PASS/FAIL, time, throughput and course reference score.", cmd_bench},
    {"boot", "boot", "Replay the MyOS opening and wallpaper.",
     "boot", "Opening, wallpaper and MyOS desktop.", cmd_boot},
    {"crypt", "crypt", "LFSR demo; SW15=1, nonzero SW[7:0] key.",
     "crypt", "Raw transformed text; BTNU reloads, Ctrl+] exits.", cmd_crypt},
    {"echo", "echo [TEXT]", "Print text literally; numbers are supported.",
     "echo Hello 2026", "Hello 2026 (no arithmetic or expansion).", cmd_echo},
    {"eval", "eval EXPRESSION", "32-bit integers, comparisons and short-circuit logic.",
     "eval (2+3)*4", "20  (0x00000014); division truncates toward zero.", cmd_eval},
    {"fib", "fib N", "Calculate Fibonacci number, N=0..46.",
     "fib 9", "fib(9) = 34", cmd_fib},
    {"hello", "hello", "Print the greeting.",
     "hello", "Hello World!", cmd_hello},
    {"ls", "ls [-l]", "List commands or all command descriptions.",
     "ls -l", "Each built-in command and its description.", cmd_ls},
    {"man", "man COMMAND", "Show a short command manual.",
     "man fib", "Usage, description, example and result.", cmd_man},
    {"mario", "mario [1|2|4]", "NES Super Mario Bros.; JTAG module required.",
     "mario", "Arrows/WASD, J jump, K run, Enter start, Esc/Q exit.", cmd_mario},
    {"maze", "maze", "Play the tilt maze on VGA.",
     "maze", "R or result Enter races the same map; N chooses a new map; Esc exits.", cmd_maze},
    {"time", "time", "Read the low 32 bits of the microsecond timer.",
     "time", "Time(us, low32): N; wraps about every 71m35s.", cmd_time},
    {"type", "type", "AM falling-letter game; 1/2/3 speed, Esc exits.",
     "type", "Pixel game on VGA; return to the same terminal.", cmd_type},
    {"uart", "uart", "Show UART configuration and queue counts.",
     "uart", "115200 8O1; RX and TX queued bytes.", cmd_uart}
};

static unsigned int command_count(void)
{
    return (unsigned int)(sizeof(commands) / sizeof(commands[0]));
}

static const char *skip_spaces(const char *s)
{
    while (*s == ' ') ++s;
    return s;
}

static int name_matches(const char *input, const char *name)
{
    while (*name && *input == *name) { ++input; ++name; }
    return *name == '\0' && (*input == '\0' || *input == ' ');
}

static void error_line(const char *text)
{
    console_set_color(CONSOLE_RED);
    putstr(text);
    putch('\n');
    console_set_color(CONSOLE_WHITE);
}

static int no_arguments(const char *args, const char *usage)
{
    if (*args == '\0') return 1;
    console_set_color(CONSOLE_RED);
    putstr("Usage: "); putstr(usage); putch('\n');
    console_set_color(CONSOLE_WHITE);
    return 0;
}

static void cmd_ls(const char *args)
{
    int detailed = name_matches(args,"-l") && !*skip_spaces(args + 2);
    if (!detailed && !no_arguments(args, "ls [-l]")) return;
    for (unsigned i=0; i<command_count(); ++i) {
        const char *name=commands[i].name;
        unsigned padding=10;
        console_set_color(CONSOLE_CYAN);
        while (*name) { putch(*name++); --padding; }
        if (!detailed && ((i+1u)%4u==0u || i+1u==command_count())) {
            putch('\n');
            continue;
        }
        while (padding--) putch(' ');
        if (detailed) {
            console_set_color(CONSOLE_WHITE);
            putstr(commands[i].description);
            putch('\n');
        }
    }
    console_set_color(CONSOLE_WHITE);
}

static void cmd_man(const char *args)
{
    unsigned int i;
    const command_entry *entry;
    if (*args == '\0') {
        error_line("Usage: man COMMAND");
        cmd_ls("");
        return;
    }
    for (i=0; i<command_count(); ++i) {
        const char *rest=args;
        if (!name_matches(args,commands[i].name)) continue;
        while (*rest && *rest!=' ') ++rest;
        if (*skip_spaces(rest) != '\0') break;
        entry=&commands[i];
        console_set_color(CONSOLE_YELLOW);
        putstr(entry->name); putstr(" - manual\n");
        console_set_color(CONSOLE_WHITE);
        putstr("Usage: "); putstr(entry->usage); putch('\n');
        putstr(entry->description); putch('\n');
        putstr("Example: "); putstr(entry->example); putch('\n');
        putstr("Result: "); putstr(entry->result); putch('\n');
        return;
    }
    error_line("No manual entry. Use: man COMMAND; ls lists commands.");
}

static void cmd_echo(const char *args) { putstr(args); putch('\n'); }
static void cmd_hello(const char *args)
{
    if (no_arguments(args,"hello")) putstr("Hello World!\n");
}
static void cmd_time(const char *args)
{
    volatile const uint32_t *timer=(volatile const uint32_t *)TIMER_LOW_ADDR;
    if (!no_arguments(args,"time")) return;
    putstr("Time(us, low32): "); print_uint32(*timer); putch('\n');
}
static void cmd_fib(const char *args)
{
    int n=my_atoi(args);
    if (n<0 || n>46) { error_line("Usage: fib 0..46"); return; }
    putstr("fib("); print_int(n); putstr(") = ");
    print_int(calc_fib(n)); putch('\n');
}
static void cmd_uart(const char *args)
{
    uint32_t levels;
    if (!no_arguments(args,"uart")) return;
    levels=uart_get_levels();
    putstr("UART: 115200 8O1, polling, no flow control\nRX queued: ");
    print_uint32(levels & 0x7fu);
    putstr(", TX queued: "); print_uint32((levels>>8)&0x7fu); putch('\n');
}
static void cmd_mario(const char *args)
{
    unsigned interval=2;
    if(*args) {
        if(name_matches(args,"1")) interval=1;
        else if(name_matches(args,"2")) interval=2;
        else if(name_matches(args,"4")) interval=4;
        else { no_arguments("invalid","mario [1|2|4]"); return; }
    }
    mario_run(interval);
}
static void cmd_about(const char *args)
{
    if (no_arguments(args,"about")) show_about();
}
static void cmd_boot(const char *args)
{
    if (no_arguments(args,"boot")) boot_show();
}
static void cmd_maze(const char *args)
{
    if (no_arguments(args, "maze")) maze_run();
}

static void cmd_crypt(const char *args)
{
    if (no_arguments(args,"crypt")) uart_crypto_demo();
}

void shell_execute(const char *line)
{
    unsigned int i;
    const char *args;
    line=skip_spaces(line);
    console_set_color(CONSOLE_WHITE);
    if (*line=='\0') return;
    for (i=0; i<command_count(); ++i) {
        if (!name_matches(line,commands[i].name)) continue;
        args=line;
        while (*args && *args!=' ') ++args;
        commands[i].run(skip_spaces(args));
        console_set_color(CONSOLE_WHITE);
        return;
    }
    audio_unknown_command();
    error_line("Unknown Command; use ls or man COMMAND.");
}

void shell_prompt(void)
{
    console_set_color(CONSOLE_GREEN);
    putstr("MyOS > ");
    console_set_color(CONSOLE_WHITE);
}

/* 补全与 ls/man 使用同一张命令表，不另维护命令名称副本。 */
unsigned int shell_matches(const char *prefix, unsigned int len,
                           const char **matches, unsigned int capacity)
{
    unsigned int i,n=0;
    for(i=0;i<command_count();++i) {
        if(my_strncmp(prefix,commands[i].name,(int)len)) continue;
        if(n<capacity) matches[n]=commands[i].name;
        ++n;
    }
    return n;
}

/* AM 应用只在参数合法时启动，参数错误沿用红色提示，不触发音效。 */
static void cmd_type(const char *args)
{
    if(no_arguments(args,"type")) am_launch_typing();
}
static void cmd_bench(const char *args)
{
    int runs=*args?my_atoi(args):10000;
    if(runs<100 || runs>1000000) { error_line("Usage: bench 100..1000000"); return; }
    am_launch_benchmark((unsigned int)runs);
}
static void cmd_amtest(const char *args)
{
    if(no_arguments(args,"amtest")) am_show_info();
}

/* eval 与 echo 分工：前者计算整数表达式，后者继续原样输出文本。 */
static void cmd_eval(const char *args)
{
    if(!*args) { error_line("Usage: eval EXPRESSION"); return; }
    eval_execute(args);
}
