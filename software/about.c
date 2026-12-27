/* 软件模块 | about.c | 显示系统状态与平台信息 */
#include "sys.h"
#include "ddr_video.h"

/* 左栏固定 30 格；右栏留在终端 70 列以内。
 * 高低高重读，避免低 32 位回卷时拼出错误的运行时间。 */
static void two(unsigned n)
{
    if(n<10u) putch('0');
    print_uint32(n);
}

void show_about(void)
{
    static const char *const logo[][2]={
        {" __  __        ","  __|_  ____ "},
        {"|  \\/  |       "," /  | \\/ ___|"},
        {"| |\\/| |_   _  ","|     |\\___ \\"},
        {"| |  | | | | | ","|     | ___) |"},
        {"|_|  |_|\\__, | "," \\___/ |____/"},
        {"        |___/  ",""}
    };
    static const char *const lines[]={
        "OS       MyOS","Authors  wxr & zbn","Board    Nexys A7-100T",
        "FPGA     Artix-7 XC7A100T","CPU      RV32IM @ 50 MHz",
        "Pipeline 5-stage","Cache    4 KiB I$ + 4 KiB D$",
        "Memory   128 MiB DDR2 ","Display  ","Graphics RGB444 / 3 DDR buffers",
        "Uptime   "
    };
    volatile uint32_t *timer=(volatile uint32_t *)TIMER_BASE;
    uint32_t hi,lo,status=ddr_video_status();
    do { hi=timer[1];lo=timer[0]; } while(timer[1]!=hi);
    uint32_t seconds=(uint32_t)((((uint64_t)hi<<32)|lo)/1000000u);
    for(unsigned r=0;r<16u;r++) {
        unsigned col=0;
        if(r>=2u && r<8u) for(unsigned part=0;part<2u;part++) {
            console_set_color(part?14:15);
            const char *p=logo[r-2u][part];
            while(*p) { putch(*p++);col++; }
        }
        while(col++<30u) putch(' ');
        if(r<2u) {
            console_set_color(r?8:10);
            putstr(r?"------------":"wxr&zbn@MyOS");
        } else if(r<13u) {
            const char *p=lines[r-2u];
            console_set_color(CONSOLE_CYAN);
            for(unsigned i=0;i<9u;i++) putch(*p++);
            console_set_color(CONSOLE_WHITE);putstr(p);
            if(r==9u) {
                console_set_color(status&1u?10:9);
                putstr(status&1u?"[Ready]":"[Not ready]");
            }
            if(r==10u) putstr(status&4u?"800x600 DDR":"640x480 terminal");
            if(r==12u) {
                two(seconds/3600u);putch(':');two(seconds/60u%60u);
                putch(':');two(seconds%60u);
            }
        } else if(r>=14u) {
            for(unsigned i=0;i<8u;i++) console_swatch((r-14u)*8u+i);
        }
        console_set_color(CONSOLE_WHITE);putch('\n');
    }
}
