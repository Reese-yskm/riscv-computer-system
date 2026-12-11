/* Host-only C tests: MMIO pages and scripted input, no FPGA or RTL. */
#define _GNU_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifdef _WIN32
#include <windows.h>
#else
#include <sys/mman.h>
#endif
#include "sys.h"
#include "nexysa7.h"
#include <klib.h>

char _end[1],_stack_bottom[1];
static unsigned int checks,received_calls;
static int scripted_game;
static char output[200000];
static size_t output_len;
#define CHECK(x) do { ++checks; if(!(x)) { fprintf(stderr,"FAIL line %d: %s\n",__LINE__,#x); exit(1); } } while(0)
static void map_page(uintptr_t at,size_t bytes)
{
#ifdef _WIN32
    CHECK(VirtualAlloc((void *)at,bytes,MEM_RESERVE|MEM_COMMIT,PAGE_READWRITE)==(void *)at);
#else
    CHECK(mmap((void *)at,bytes,PROT_READ|PROT_WRITE,MAP_PRIVATE|MAP_ANONYMOUS|MAP_FIXED,-1,0)!=(void *)-1);
#endif
}
void uart_put_byte(uint8_t c)
{
    CHECK(output_len+1<sizeof(output)); output[output_len++]=(char)c; output[output_len]=0;
}
void uart_console_putch(char c) { uart_put_byte((uint8_t)c); }
int uart_try_get(uint8_t *c)
{
    if(!scripted_game) return 0;
    *(volatile uint32_t *)TIMER_LOW_ADDR+=50000u;
    ++received_calls;
    if(received_calls==1) { *c='1'; return 1; }
    if(received_calls==18) { *c=27; return 1; }
    return 0;
}
void uart_discard_rx(void) { }
int console_uart_selected(void) { return (*(volatile uint32_t *)GPIO_BASE & (1u<<15))!=0; }
void am_host_frame_advance(void) { ++*(volatile uint32_t *)AM_GPU_FRAME; }
void serial_keys_reset(void) { }
extern int Arr_2_Glob[50][50];
extern int hit,miss,wrong,typing_previous_count;
extern struct character { char ch; int x,y,v,t; } chars[128];
void check_hit(char ch);
void game_logic_update(int frame);
void render(void);
static uint8_t hud_copy[32*640];
static AM_INPUT_KEYBRD_T scan(uint8_t code)
{
    uint32_t tail=*(volatile uint32_t *)KEY_TAIL_ADDR;
    *(volatile uint32_t *)(uintptr_t)(KEY_BUFFER_BASE+tail*4u)=code;
    *(volatile uint32_t *)KEY_TAIL_ADDR=(tail+1u)&31u;
    AM_INPUT_KEYBRD_T key; ioe_read(AM_INPUT_KEYBRD,&key); return key;
}
static int root_scan(uint8_t code)
{
    uint32_t tail=*(volatile uint32_t *)KEY_TAIL_ADDR;
    *(volatile uint32_t *)(uintptr_t)(KEY_BUFFER_BASE+tail*4u)=code;
    *(volatile uint32_t *)KEY_TAIL_ADDR=(tail+1u)&31u;
    return get_key_event();
}
int main(void)
{
    map_page(VGA_START,0x11000); map_page(KEYBOARD_BASE,4096);
    map_page(GPIO_BASE,4096); map_page(TIMER_BASE,4096);
    map_page(UART_BASE,4096); map_page(AM_GPU_BASE,4096); map_page(AM_GPU_FB_BASE,0x4b000);
    *(volatile uint32_t *)UART_STATUS_ADDR=UART_STATUS_TX_IDLE;
    char arena[256]; heap.start=arena; heap.end=arena+sizeof(arena); am_heap_reset();
    void *first=malloc(7); CHECK(first!=NULL); CHECK(((uintptr_t)first&7u)==0);
    CHECK(malloc(1000)==NULL); am_heap_reset(); CHECK(malloc(7)==first);
    char text[80];
    CHECK(snprintf(text,sizeof(text),"%05d %s %x %llu",-42,"OK",0x1ab,1234567890123ull)==26);
    CHECK(!strcmp(text,"-0042 OK 1ab 1234567890123"));
    CHECK(snprintf(text,5,"%s","abcdef")==6 && !strcmp(text,"abcd"));
    char moved[]="abcdef"; memmove(moved+1,moved,5); CHECK(!strcmp(moved,"aabcde"));

    *(volatile uint32_t *)GPIO_BASE=0; (void)ioe_init();
    CHECK(scan(0x16).keycode==AM_KEY_1);
    CHECK(scan(0x1c).keydown); CHECK(scan(0xf0).keycode==AM_KEY_NONE);
    AM_INPUT_KEYBRD_T key=scan(0x1c); CHECK(!key.keydown && key.keycode==AM_KEY_A);
    CHECK(scan(0xe0).keycode==AM_KEY_NONE); CHECK(scan(0x75).keycode==AM_KEY_UP);
    CHECK(scan(0x83).keycode==AM_KEY_F7);
    AM_TIMER_UPTIME_T timer;
    *(volatile uint32_t *)(TIMER_BASE+4)=1; *(volatile uint32_t *)TIMER_LOW_ADDR=19;
    ioe_read(AM_TIMER_UPTIME,&timer); CHECK(timer.us==((1ull<<32)|19u));
    *(volatile uint32_t *)(TIMER_BASE+4)=0;
    AM_GPU_CONFIG_T config; ioe_read(AM_GPU_CONFIG,&config);
    CHECK(config.present && !config.has_accel && config.width==640 && config.height==480);

    __am_gpu_init();
    uint32_t pixels[]={0xeeeeee,0xff0033,0x00cc33,0x2a0a29};
    AM_GPU_FBDRAW_T draw={.x=-1,.y=-1,.pixels=pixels,.w=2,.h=2,.sync=false};
    ioe_write(AM_GPU_FBDRAW,&draw);
    volatile uint8_t *fb=(volatile uint8_t *)AM_GPU_FB_BASE;
    CHECK(fb[0]==1); /* Clipping uses source [1,1], purple, not source [0,0]. */
    draw=(AM_GPU_FBDRAW_T){.x=639,.y=479,.pixels=pixels,.w=2,.h=2,.sync=false};
    ioe_write(AM_GPU_FBDRAW,&draw); CHECK(fb[307199]==2);
    draw=(AM_GPU_FBDRAW_T){.x=640,.y=480,.pixels=pixels,.w=2,.h=2,.sync=true};
    uint32_t frame=*(volatile uint32_t *)AM_GPU_FRAME;
    ioe_write(AM_GPU_FBDRAW,&draw); CHECK(*(volatile uint32_t *)AM_GPU_FRAME==frame+1);
    for(unsigned int i=0;i<30;i++) {
        uint32_t color=(i*0x12345u)&0xffffffu;
        draw=(AM_GPU_FBDRAW_T){.x=(int)i,.y=2,.pixels=&color,.w=1,.h=1,.sync=false};
        ioe_write(AM_GPU_FBDRAW,&draw); CHECK(fb[1280u+i]<16);
    }
    CHECK(am_dhrystone(100)==0); CHECK(Arr_2_Glob[8][7]==110);
    CHECK(am_dhrystone(257)==0); CHECK(Arr_2_Glob[8][7]==267);
    CHECK(am_dhrystone(0)==2);

    vga_init(); console_set_color(CONSOLE_GREEN); putstr("saved terminal");
    uint8_t snapshot[8192],attributes[8192];
    memcpy(snapshot,(void *)VGA_START,8192); memcpy(attributes,(void *)VGA_ATTR_START,8192);
    uint32_t cursor=*(volatile uint32_t *)DISP_CURSOR_COL;
    console_app_save(); console_set_color(CONSOLE_RED); putstr(" overwritten");
    console_app_restore();
    CHECK(!memcmp(snapshot,(void *)VGA_START,8192));
    CHECK(!memcmp(attributes,(void *)VGA_ATTR_START,8192));
    CHECK(*(volatile uint32_t *)DISP_CURSOR_COL==cursor);

    *(volatile uint32_t *)GPIO_BASE=1u<<15;
    for(int round=0;round<2;++round) {
        CHECK(root_scan(0x12)==0); /* Shift held when entering an application. */
        received_calls=0; scripted_game=1;
        am_launch_typing(); scripted_game=0;
        CHECK(root_scan(0x1c)=='a'); /* No stale terminal Shift after returning. */
        CHECK(received_calls==18);
        CHECK(*(volatile uint32_t *)AM_GPU_MODE==0);
        CHECK(typing_previous_count>0);
        CHECK(*(volatile uint32_t *)DISP_CURSOR_CTRL==(DISP_CURSOR_ENABLE|DISP_CURSOR_BLINK));
    }
    memset(chars,0,sizeof(chars)); hit=miss=wrong=0; typing_previous_count=0;
    chars[0]=(struct character){ .ch='A',.x=16,.y=40,.v=4,.t=0 };
    check_hit('A'); CHECK(hit==1 && chars[0].v<0);
    game_logic_update(1); render();
    memcpy(hud_copy,(void *)AM_GPU_FB_BASE,sizeof(hud_copy));
    game_logic_update(2); render();
    CHECK(!memcmp(hud_copy,(void *)AM_GPU_FB_BASE,sizeof(hud_copy)));
    check_hit('Z'); CHECK(wrong==1);
    chars[0]=(struct character){ .ch='B',.x=16,.y=463,.v=5,.t=0 };
    game_logic_update(3); CHECK(miss==1 && chars[0].v==0);
    CHECK(strstr(output,"Result       : PASS")!=NULL);
    CHECK(strstr(output,"Typing game finished; terminal restored.")!=NULL);
    fprintf(stderr,"AM host tests: %u checks, PASS\n",checks);
    return 0;
}
