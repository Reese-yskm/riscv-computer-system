/* Linux/WSL host-only test: simulated MMIO pages, UART capture.
 * Tests actual shell.c/sys.c; does not run FPGA RTL or open a serial port. */
#define _GNU_SOURCE
#include <assert.h>
#include <stdio.h>
#include <string.h>
#ifdef _WIN32
#include <windows.h>
#else
#include <sys/mman.h>
#endif
#include "sys.h"
#include "eval.h"

static int maze_calls;
static unsigned mario_calls;
void mario_run(unsigned interval) { ++mario_calls; assert(interval==1 || interval==2 || interval==4); }
void boot_show(void) { putstr("replay\n"); }
void show_about(void) { putstr("info\n"); }
static char captured[200000];
static unsigned int captured_count;
static unsigned int checks;
static unsigned int crypto_calls, beep_calls, typing_calls, bench_calls, info_calls;
void am_launch_typing(void) { ++typing_calls; }
void am_launch_benchmark(unsigned int runs) { ++bench_calls; assert(runs>=100 && runs<=1000000); }
void am_show_info(void) { ++info_calls; }
void audio_unknown_command(void) { ++beep_calls; }

static void *map_mmio(uintptr_t address, size_t bytes)
{
#ifdef _WIN32
    void *result=VirtualAlloc((void *)address,bytes,MEM_RESERVE|MEM_COMMIT,PAGE_READWRITE);
    assert(result==(void *)address);
#else
    void *result=mmap((void *)address,bytes,PROT_READ|PROT_WRITE,
                      MAP_PRIVATE|MAP_ANONYMOUS|MAP_FIXED,-1,0);
    assert(result!=MAP_FAILED);
#endif
    return result;
}

static void capture(char ch)
{
    assert(captured_count+1u<sizeof(captured));
    captured[captured_count++]=ch;
    captured[captured_count]='\0';
}
void uart_put_byte(uint8_t value) { capture((char)value); }
void uart_console_putch(char ch) { capture(ch); }
uint32_t uart_get_levels(void) { return (3u<<8)|2u; }
void uart_crypto_demo(void) { ++crypto_calls; }

static void check(int ok)
{
    ++checks;
    assert(ok);
}
static void plain_text(char *dest)
{
    unsigned int i=0, j=0;
    while (i<captured_count) {
        if ((unsigned char)captured[i]==27 && captured[i+1]=='[') {
            i+=2;
            while (i<captured_count && captured[i]!='m') ++i;
            if (i<captured_count) ++i;
        } else dest[j++]=captured[i++];
    }
    dest[j]='\0';
}
static void execute_expect(const char *command, const char *expected)
{
    char plain[8192];
    captured_count=0;
    captured[0]='\0';
    shell_execute(command);
    plain_text(plain);
    if (strcmp(plain,expected)!=0)
        fprintf(stderr,"Command: %s\nExpected: [%s]\nActual: [%s]\n",command,expected,plain);
    check(strcmp(plain,expected)==0);
}

int main(void)
{
    volatile unsigned char *chars=(volatile unsigned char *)VGA_START;
    volatile unsigned char *attrs=(volatile unsigned char *)VGA_ATTR_START;
    unsigned int i;
    (void)map_mmio(VGA_START,0x11000);
    (void)map_mmio(TIMER_BASE,4096);
    *(volatile uint32_t *)TIMER_LOW_ADDR=12345;

    vga_init();
    for(i=0;i<8192;i++) check(chars[i]==' ' && attrs[i]==CONSOLE_WHITE);
    shell_prompt();
    check(memcmp((const void *)chars,"MyOS > ",7)==0);
    for(i=0;i<7;i++) check(attrs[i]==CONSOLE_GREEN);
    vga_putch('9'); check(chars[7]=='9' && attrs[7]==CONSOLE_WHITE);
    check(strstr(captured,"\033[0;32;40m")!=NULL);
    check(strstr(captured,"\033[0;37;40m")!=NULL);

    execute_expect("echo 12345","12345\n");
    execute_expect("echo Hello 2026","Hello 2026\n");
    execute_expect("echo A  B !  ","A  B !  \n");
    execute_expect("echo 1+2","1+2\n");
    execute_expect("echo \"42\"","\"42\"\n");
    execute_expect("echo", "\n");
    execute_expect("  echo   42", "42\n");
    execute_expect("   ", "");
    execute_expect("mario","");
    execute_expect("mario 4",""); check(mario_calls==2);
    execute_expect("mario 3","Usage: mario [1|2|4]\n"); check(mario_calls==2);
    execute_expect("about","info\n");
    execute_expect("boot","replay\n");
    execute_expect("boot now","Usage: boot\n");
    execute_expect("maze", ""); check(maze_calls==1);
    execute_expect("maze extra", "Usage: maze\n"); check(maze_calls==1);
    execute_expect("ls","about     amtest    bench     boot\ncrypt     echo      eval      fib\nhello     ls        man       mario\nmaze      time      type      uart\n");
    execute_expect("ls -l","about     Show MyOS and live board information.\namtest    Show AM platform and device capabilities.\nbench     Dhrystone; 100..1000000 runs, default 10000.\nboot      Replay the MyOS opening and wallpaper.\ncrypt     LFSR demo; SW15=1, nonzero SW[7:0] key.\necho      Print text literally; numbers are supported.\neval      32-bit integers, comparisons and short-circuit logic.\nfib       Calculate Fibonacci number, N=0..46.\nhello     Print the greeting.\nls        List commands or all command descriptions.\nman       Show a short command manual.\nmario     NES Super Mario Bros.; JTAG module required.\nmaze      Play the tilt maze on VGA.\ntime      Read the low 32 bits of the microsecond timer.\ntype      AM falling-letter game; 1/2/3 speed, Esc exits.\nuart      Show UART configuration and queue counts.\n");
    check(strstr(captured,"\033[0;36;40m")!=NULL);
    execute_expect("man fib","fib - manual\nUsage: fib N\nCalculate Fibonacci number, N=0..46.\nExample: fib 9\nResult: fib(9) = 34\n");
    check(strstr(captured,"\033[0;33;40m")!=NULL);
    execute_expect("man","Usage: man COMMAND\nabout     amtest    bench     boot\ncrypt     echo      eval      fib\nhello     ls        man       mario\nmaze      time      type      uart\n");
    execute_expect("man fib extra","No manual entry. Use: man COMMAND; ls lists commands.\n");
    execute_expect("man missing","No manual entry. Use: man COMMAND; ls lists commands.\n");
    execute_expect("echoes 123","Unknown Command; use ls or man COMMAND.\n");
    check(strstr(captured,"\033[0;31;40m")!=NULL);
    execute_expect("ls files","Usage: ls [-l]\n");
    execute_expect("hello extra","Usage: hello\n");
    execute_expect("hello","Hello World!\n");
    execute_expect("fib 9","fib(9) = 34\n");
    execute_expect("fib 46","fib(46) = 1836311903\n");
    execute_expect("fib","Usage: fib 0..46\n");
    execute_expect("fib 47","Usage: fib 0..46\n");
    execute_expect("fib 1 2","Usage: fib 0..46\n");
    execute_expect("time","Time(us, low32): 12345\n");
    execute_expect("uart","UART: 115200 8O1, polling, no flow control\nRX queued: 2, TX queued: 3\n");
    execute_expect("crypt",""); check(crypto_calls==1);

    check(beep_calls==1); /* Only echoes is an unknown command; argument errors remain silent. */

    execute_expect("type", ""); check(typing_calls==1);
    execute_expect("bench", ""); execute_expect("bench 100", ""); check(bench_calls==2);
    execute_expect("bench 0", "Usage: bench 100..1000000\n"); check(bench_calls==2);
    execute_expect("type extra", "Usage: type\n"); check(typing_calls==1);
    execute_expect("amtest", ""); check(info_calls==1); check(beep_calls==1);

    /* eval 的语义、短路和错误路径；仅准备用例，本轮不执行。 */
    execute_expect("eval 1+2", "3  (0x00000003)\n");
    execute_expect("eval 2+3*4", "14  (0x0000000E)\n");
    execute_expect("eval (2+3)*4", "20  (0x00000014)\n");
    execute_expect("eval -5+2", "-3  (0xFFFFFFFD)\n");
    execute_expect("eval 7/2", "3  (0x00000003)\n");
    execute_expect("eval -7/2", "-3  (0xFFFFFFFD)\n");
    execute_expect("eval -7%3", "-1  (0xFFFFFFFF)\n");
    execute_expect("eval 0x10+10", "26  (0x0000001A)\n");
    execute_expect("eval 2147483647+1", "-2147483648  (0x80000000)\n");
    execute_expect("eval 0x80000000/-1", "-2147483648  (0x80000000)\n");
    execute_expect("eval 0x80000000%-1", "0  (0x00000000)\n");
    execute_expect("eval 0xFFFFFFFF<0", "1  (0x00000001)\n");
    execute_expect("eval (3<5)&&(2==2)", "1  (0x00000001)\n");
    execute_expect("eval !0 || 1/0", "1  (0x00000001)\n");
    execute_expect("eval 0&&(1/0)", "0  (0x00000000)\n");
    execute_expect("eval 1/0", "Error: division by zero\n");
    execute_expect("eval 1%0", "Error: remainder by zero\n");
    execute_expect("eval (1+2", "Error: missing ')'\n");
    execute_expect("eval 1+", "Error: expected a number or '('\n");
    execute_expect("eval 0x", "Error: expected hexadecimal digits after 0x\n");
    execute_expect("eval 4294967296", "Error: number exceeds 32 bits\n");
    execute_expect("eval", "Usage: eval EXPRESSION\n");
    check(beep_calls==1); /* 表达式错误不增加未知命令音效次数。 */
    {
        eval_result_t result;
        check(eval_expression("1!=2 && 3>=3 && 4<=5",&result) && result.value==1u);
        check(eval_expression("0 || 2 && 3",&result) && result.value==1u);
        check(eval_expression("0xFFFFFFFF*2",&result) && result.value==0xfffffffeu);
        check(!eval_expression("0 && (1+)",&result)); /* 短路仍检查语法。 */
        check(!eval_expression("1 2",&result));
        char nested[64]; unsigned int n;
        for(n=0;n<26u;++n) nested[n]='(';
        nested[26]='1';
        for(n=27;n<53u;++n) nested[n]=')';
        nested[53]=0;
        check(!eval_expression(nested,&result));
        check(!strcmp(result.error,"expression nesting too deep"));
    }

    /* Newline at row 29 scrolls both planes by one row. */
    captured_count=0;
    vga_init();
    for(i=0;i<30;i++) {
        console_set_color((uint8_t)(i%7u+1u));
        vga_putch((char)('A'+i%26u));
        vga_putch('\n');
    }
    for(i=0;i<29;i++) {
        check(chars[i*128u]==(unsigned char)('A'+(i+1u)%26u));
        check(attrs[i*128u]==(i+1u)%7u+1u);
    }
    check(chars[29u*128u]==' ' && attrs[29u*128u]==CONSOLE_WHITE);
    console_set_color(CONSOLE_RED); vga_putch('X'); vga_putch('\b');
    check(chars[29u*128u]==' ' && attrs[29u*128u]==CONSOLE_RED);
    console_set_color(CONSOLE_WHITE); vga_putch('2');
    check(chars[29u*128u]=='2' && attrs[29u*128u]==CONSOLE_WHITE);
    /* Auto-wrap at 70 columns and erasing across a row retain attributes. */
    vga_init(); console_set_color(CONSOLE_CYAN);
    for(i=0;i<70;i++) vga_putch('x');
    check(*(volatile uint32_t *)DISP_CURSOR_ROW==1);
    check(*(volatile uint32_t *)DISP_CURSOR_COL==0);
    vga_putch('\b');
    check(chars[69]==' ' && attrs[69]==CONSOLE_CYAN);
    check(*(volatile uint32_t *)DISP_CURSOR_ROW==0);
    check(*(volatile uint32_t *)DISP_CURSOR_COL==69);
    printf("Console host tests: %u checks, PASS\n",checks);
    return 0;
}

void maze_run(void) { ++maze_calls; }
