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
#include "am_apps.h"
#include "nexysa7.h"
#include <klib.h>
#include <am-graphics.h>
#include "ddr_video.h"
#include <limits.h>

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
    if(scripted_game==1 && received_calls==1) { *c='1'; return 1; }
    if(received_calls==18) { *c=27; return 1; }
    return 0;
}
void uart_discard_rx(void) { }
int console_uart_selected(void) { return (*(volatile uint32_t *)GPIO_BASE & (1u<<15))!=0; }
void am_host_frame_advance(void) { ++*(volatile uint32_t *)AM_GPU_FRAME; }
void serial_keys_reset(void) { }
extern int Arr_2_Glob[50][50];
extern int hit,miss,wrong,typing_previous_count,speed;
extern struct character { char ch; int x,y,v,t; } chars[128];
static unsigned last_effect;
void audio_game_effect(unsigned effect) { last_effect=effect; }
void check_hit(char ch);
void game_logic_update(int frame);
void render(bool console_stats);
static uint8_t hud_copy[32*640];
/* 模拟帧边界的延迟确认，不在写寄存器的同一时刻切前台。
 * 每次 DDR 写都检查角色及行边界；原字符显存仍由真实 sys.c 管理。 */
static unsigned int video_delay,pending_slot,video_presents;
static uint32_t pending_base;
static int pending_enable,video_stall;
static unsigned long ddr_writes;
static uint16_t expected_ddr[800*600];
static volatile uint32_t *video_regs=(volatile uint32_t *)DDR_VIDEO_BASE;
uint32_t am_host_video_read(unsigned offset)
{
    if(offset==0x84u) {
        CHECK(video_regs[0x40u/4u]&0x100u);
        return 0x4d5a3200u | video_regs[offset/4u];
    }
    return video_regs[offset/4u];
}
void am_host_video_write(unsigned offset,uint32_t value)
{
    if(offset==0u || offset==0x2cu) {
        CHECK((video_regs[0x14u/4u]&2u)==0);
        CHECK(value<=1u);
        if(offset==0x2cu) CHECK((video_regs[0x14u/4u]&4u)!=0);
        pending_slot=video_regs[0x28u/4u];CHECK(pending_slot<3u);
        pending_base=video_regs[(pending_slot==0u?0x10u:pending_slot==1u?0x20u:0x24u)/4u];
        pending_enable=offset==0u?(int)value:1;
        video_regs[0x14u/4u]|=2u;video_delay=3;
        if(offset==0u)video_regs[0]=value;
    } else {
        CHECK(offset==0x10u || offset==0x20u || offset==0x24u || offset==0x28u || offset==0x84u);
        video_regs[offset/4u]=value;
    }
}
void am_host_video_poll(void)
{
    *(volatile uint32_t *)TIMER_LOW_ADDR+=1000u;
    if(video_delay && !video_stall && --video_delay==0u) {
        video_regs[0x14u/4u]=(video_regs[0x14u/4u]&1u)|(pending_enable?4u:0u);
        video_regs[0x30u/4u]=pending_base;video_regs[0x34u/4u]=pending_slot;
        ++video_regs[0x38u/4u];++video_regs[0x18u/4u];++video_presents;
    }
}
void am_host_gpu_store(unsigned slot,unsigned offset,uint32_t value,unsigned bytes)
{
    uint32_t status=video_regs[0x14u/4u];
    if(slot>=3u || (bytes!=2u && bytes!=4u) || offset%bytes ||
       offset>=DDR_VIDEO_FRAME_BYTES || offset%DDR_VIDEO_STRIDE+bytes>1600u ||
       ((status&4u) && slot==video_regs[0x34u/4u]) || ((status&2u) && slot==pending_slot))
        CHECK(!"Write to foreground/pending buffer or outside active pixels");
    uintptr_t at=DDR_VIDEO_DEFAULT_FB+slot*DDR_VIDEO_SLOT_BYTES+offset;
    if(bytes==4u)*(volatile uint32_t *)at=value;else *(volatile uint16_t *)at=(uint16_t)value;
    ++ddr_writes;
}
static uint16_t ddr_pixel(unsigned slot,unsigned x,unsigned y)
{
    return *(volatile uint16_t *)(uintptr_t)(DDR_VIDEO_DEFAULT_FB+slot*DDR_VIDEO_SLOT_BYTES+y*DDR_VIDEO_STRIDE+x*2u);
}
static uint16_t reference_color(uint32_t value)
{
    return (uint16_t)((((value>>20)&15u)<<8)|(((value>>12)&15u)<<4)|((value>>4)&15u));
}
static void expected_draw(int x,int y,const uint32_t *pixels,int width,int height)
{
    for(int row=0;row<height;++row)for(int col=0;col<width;++col) {
        int64_t xx=(int64_t)x+col,yy=(int64_t)y+row;
        if(xx>=0 && xx<800 && yy>=0 && yy<600)
            expected_ddr[(size_t)yy*800u+(size_t)xx]=reference_color(pixels[row*width+col]);
    }
}
static void check_ddr_frames(void)
{
    for(unsigned slot=0;slot<3u;++slot)for(unsigned y=0;y<600u;++y) {
        for(unsigned x=0;x<800u;++x)
            if(ddr_pixel(slot,x,y)!=expected_ddr[y*800u+x])CHECK(!"Incremental frame content mismatch");
        volatile const uint8_t *padding=(volatile const uint8_t *)(uintptr_t)(DDR_VIDEO_DEFAULT_FB+slot*DDR_VIDEO_SLOT_BYTES+y*DDR_VIDEO_STRIDE);
        for(unsigned offset=1600;offset<2048u;++offset)if(padding[offset]!=0xa5u)CHECK(!"Row padding overwritten");
    }
    CHECK(1);
}
static void sync_ddr(void)
{
    AM_GPU_FBDRAW_T flush={.sync=true};ioe_write(AM_GPU_FBDRAW,&flush);
    CHECK(am_graphics_ok());CHECK((video_regs[0x14u/4u]&6u)==4u);
    check_ddr_frames();
}
static void test_scene_stream(void)
{
    CHECK(am_graphics_prepare());
    CHECK(am_graphics_show());
    const uint16_t row[]={0x1bf,0x395,0xfd5};
    unsigned previous=video_regs[0x34u/4u];
    unsigned long before=ddr_writes;
    am_graphics_scene_row(12,100,row,3);
    CHECK(ddr_writes-before==6u);
    CHECK(ddr_pixel(previous,12,100)==0);
    CHECK(am_graphics_show());
    unsigned active=video_regs[0x34u/4u];
    CHECK(active==(previous+1u)%3u);
    CHECK(ddr_pixel(active,12,100)==row[0] && ddr_pixel(active,13,101)==row[0]);
    CHECK(ddr_pixel(active,16,101)==row[2] && ddr_writes-before==6u);
    CHECK(ddr_pixel(previous,12,100)==0);
    CHECK(am_graphics_prepare());
    CHECK(am_graphics_show());
    video_regs[0x40u/4u]=0x103u;
    am_graphics_maze_scale(true);
    CHECK(video_regs[0x84u/4u]==1u);
    unsigned compact=am_graphics_scene_slot();
    before=ddr_writes;
    am_graphics_scene_row(80,154,row,3);
    am_graphics_scene_row(86,156,row,3);
    CHECK(ddr_writes-before==4u);
    CHECK(am_graphics_show() && ddr_writes-before==4u);
    CHECK(ddr_pixel(compact,80,154)==row[0] && ddr_pixel(compact,82,154)==row[2]);
    CHECK(ddr_pixel(compact,83,156)==row[0] && ddr_pixel(compact,85,156)==row[2]);
    CHECK(ddr_pixel(compact,80,155)==0);
    CHECK(am_graphics_prepare());
    CHECK(video_regs[0x84u/4u]==0u);
    video_regs[0x40u/4u]=3u;
    CHECK(am_graphics_show());
    am_graphics_native_span(13,100,row,3);
    CHECK(am_graphics_show());
    for(unsigned slot=0;slot<3;++slot) {
        CHECK(ddr_pixel(slot,12,100)==0 && ddr_pixel(slot,16,100)==0);
        CHECK(ddr_pixel(slot,13,100)==row[0] && ddr_pixel(slot,14,100)==row[1]);
        CHECK(ddr_pixel(slot,15,100)==row[2] && ddr_pixel(slot,15,101)==0);
    }
    CHECK(am_graphics_end());
}
static int root_scan(uint8_t code);
extern int screen_w,screen_h;
static void test_ddr_backend(void)
{
    CHECK(am_graphics_end());video_regs[0x14u/4u]=1u;am_gpu_probe();
    AM_GPU_CONFIG_T config;unsigned long before=ddr_writes;
    ioe_read(AM_GPU_CONFIG,&config);
    CHECK(config.width==800 && config.height==600 && config.vmemsz==(int)DDR_VIDEO_FRAME_BYTES);
    CHECK(ddr_writes==before);CHECK(am_graphics_is_ddr());
    memset((void *)(uintptr_t)DDR_VIDEO_DEFAULT_FB,0xa5,3u*DDR_VIDEO_SLOT_BYTES);
    /* 底色只写一遍，准备时不切换显示；首帧显示后仍保持三槽一致。 */
    before=ddr_writes;
    for(unsigned i=0;i<800u*600u;++i) expected_ddr[i]=reference_color(0x2a0a29u);
    CHECK(am_graphics_prepare_color(0x2a0a29u));
    CHECK(ddr_writes-before==3u*600u*400u);
    CHECK((video_regs[0x14u/4u]&6u)==0u);
    check_ddr_frames();sync_ddr();check_ddr_frames();
    CHECK(am_graphics_end());
    memset(expected_ddr,0,sizeof(expected_ddr));
    CHECK(am_graphics_prepare());CHECK((video_regs[0x14u/4u]&4u)==0);check_ddr_frames();
    uint32_t pixels[]={0xeeeeee,0xff0033,0x00cc33,0x2a0a29,0x1248ac,0x13579b};
    AM_GPU_FBDRAW_T draw={.x=-1,.y=-1,.pixels=pixels,.w=2,.h=2};
    ioe_write(AM_GPU_FBDRAW,&draw);expected_draw(-1,-1,pixels,2,2);
    CHECK(ddr_pixel(0,0,0)==0);CHECK(ddr_pixel(1,0,0)==reference_color(pixels[3]));
    draw=(AM_GPU_FBDRAW_T){.x=1,.y=4,.pixels=pixels,.w=3,.h=2};
    ioe_write(AM_GPU_FBDRAW,&draw);expected_draw(1,4,pixels,3,2);
    sync_ddr();CHECK(video_regs[0x34u/4u]==1u);
    draw=(AM_GPU_FBDRAW_T){.x=799,.y=599,.pixels=pixels,.w=2,.h=2};
    ioe_write(AM_GPU_FBDRAW,&draw);expected_draw(799,599,pixels,2,2);
    CHECK(ddr_pixel(1,799,599)==0);before=ddr_writes;
    sync_ddr();CHECK(video_regs[0x34u/4u]==2u);
    CHECK(ddr_writes==before+1u); /* 单像素修改只补一个旧前台字，不复制整帧。 */
    draw=(AM_GPU_FBDRAW_T){.x=2,.y=5,.pixels=pixels,.w=1,.h=1};
    ioe_write(AM_GPU_FBDRAW,&draw);expected_draw(2,5,pixels,1,1);
    sync_ddr();CHECK(video_regs[0x34u/4u]==0u);
    unsigned presents=video_presents;sync_ddr();CHECK(video_presents==presents);
    uint32_t many[32];
    for(unsigned i=0;i<32u;++i)many[i]=((i&15u)<<20)|((i>>4)<<12)|(((i*3u)&15u)<<4);
    draw=(AM_GPU_FBDRAW_T){.x=0,.y=10,.pixels=many,.w=32,.h=1};
    ioe_write(AM_GPU_FBDRAW,&draw);expected_draw(0,10,many,32,1);sync_ddr();
    for(unsigned i=0;i<32u;++i)for(unsigned j=0;j<i;++j)CHECK(ddr_pixel(1,i,10)!=ddr_pixel(1,j,10));
    draw=(AM_GPU_FBDRAW_T){.x=798,.y=20,.pixels=pixels,.w=3,.h=2};
    ioe_write(AM_GPU_FBDRAW,&draw);expected_draw(798,20,pixels,3,2);sync_ddr();
    before=ddr_writes;
    draw=(AM_GPU_FBDRAW_T){.x=INT_MAX,.y=INT_MAX,.pixels=pixels,.w=2,.h=2};ioe_write(AM_GPU_FBDRAW,&draw);
    draw=(AM_GPU_FBDRAW_T){.x=INT_MIN,.y=INT_MIN,.pixels=pixels,.w=INT_MAX,.h=INT_MAX};ioe_write(AM_GPU_FBDRAW,&draw);
    CHECK(ddr_writes==before && am_graphics_ok());
    CHECK(am_graphics_end());CHECK((video_regs[0x14u/4u]&6u)==0u);CHECK(*(volatile uint32_t *)AM_GPU_MODE==0);

    /* 预先生成“原终端 + 返回提示”的完整期望画面，验证启动器恢复。 */
    uint8_t chars_expected[8192],attrs_expected[8192];
    vga_init();console_set_color(CONSOLE_GREEN);
        for(unsigned line=0;line<70u;++line)putch('\n'); /* 覆盖滚动与 64 行环形缓冲回卷。 */
        putstr("saved DDR terminal");
    putstr("Typing game finished; terminal restored.\n");
    memcpy(chars_expected,(void *)VGA_START,8192);memcpy(attrs_expected,(void *)VGA_ATTR_START,8192);
    uint32_t expected_top=*(volatile uint32_t *)DISP_TOP_ROW;
    uint32_t expected_row=*(volatile uint32_t *)DISP_CURSOR_ROW,expected_col=*(volatile uint32_t *)DISP_CURSOR_COL;
    *(volatile uint32_t *)GPIO_BASE=1u<<15;
    for(unsigned round=0;round<2u;++round) {
        vga_init();console_set_color(CONSOLE_GREEN);
        for(unsigned line=0;line<70u;++line)putch('\n'); /* 覆盖滚动与 64 行环形缓冲回卷。 */
        putstr("saved DDR terminal");
        CHECK(root_scan(0x12)==0);
        received_calls=0;scripted_game=1;am_launch_typing();scripted_game=0;
        CHECK(received_calls==18);CHECK(screen_w==800 && screen_h==600);
        CHECK((video_regs[0x14u/4u]&6u)==0u);CHECK(root_scan(0x1c)=='a');
        CHECK(!memcmp(chars_expected,(void *)VGA_START,8192));
        CHECK(!memcmp(attrs_expected,(void *)VGA_ATTR_START,8192));
        CHECK(*(volatile uint32_t *)DISP_TOP_ROW==expected_top);
        CHECK(*(volatile uint32_t *)DISP_CURSOR_ROW==expected_row && *(volatile uint32_t *)DISP_CURSOR_COL==expected_col);
        CHECK(*(volatile uint32_t *)DISP_CURSOR_CTRL==(DISP_CURSOR_ENABLE|DISP_CURSOR_BLINK));
    }
    /* Desktop launch has no speed selection, and the hidden text layer
     * stays blank until the caller restores it behind the desktop. */
    console_app_save_and_hide();
    CHECK(*(volatile uint32_t *)DISP_CURSOR_CTRL==0);
    unsigned int presents_before=video_presents;
    size_t output_before=output_len;
    received_calls=0;scripted_game=2;
    CHECK(am_launch_typing_desktop());
    scripted_game=0;
    CHECK(received_calls==18 && speed==2);
    CHECK(video_presents>presents_before && output_len==output_before);
    for(unsigned i=0;i<8192u;++i) CHECK(((volatile char *)VGA_START)[i]==' ');
    console_app_restore();
    CHECK(!memcmp(chars_expected,(void *)VGA_START,8192));

    /* 丢失换帧确认时不永久卡住；确认恢复后可关闭显示并再次进入。 */
    CHECK(am_graphics_prepare());video_stall=1;CHECK(!am_graphics_show());CHECK(!am_graphics_ok());
    video_stall=0;CHECK(am_graphics_end());CHECK((video_regs[0x14u/4u]&6u)==0u);
    CHECK(am_graphics_prepare());CHECK(am_graphics_show());
    video_regs[0x14u/4u]&=~5u; /* 失去 ready 时 active=0，仍必须关闭旧 enable。 */
    CHECK(am_graphics_end());CHECK(video_regs[0]==0u);video_regs[0x14u/4u]=1u;
    fprintf(stderr,"DDR backend: delayed commits, role checks, incremental frames and terminal restore PASS (%lu writes)\n",ddr_writes);
}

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
    map_page(DDR_VIDEO_BASE,4096);map_page(DDR_VIDEO_DEFAULT_FB,3u*DDR_VIDEO_SLOT_BYTES);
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

    video_regs[0x14u/4u]=1u; /* 配置查询后不因就绪变化改变该会话的分辨率。 */
    CHECK(__am_gpu_init()==0);ioe_read(AM_GPU_CONFIG,&config);CHECK(config.width==640);
    video_regs[0x14u/4u]=0u;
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
    /* Simulate repeated spawns and check the distribution on both display widths. */
    extern int screen_w;
    int saved_width=screen_w;
    for (int width=640;width<=800;width+=160) {
        screen_w=width;
        int previous_half=-1;
        for (int i=0;i<32;++i) {
            game_logic_update(0);
            CHECK(chars[0].ch && chars[0].x>=0 && chars[0].x<=width-8);
            int half=chars[0].x>=(width-8+1)/2;
            CHECK(half!=previous_half);
            previous_half=half;
            memset(chars,0,sizeof(chars));
        }
    }
    screen_w=saved_width;
    chars[0]=(struct character){ .ch='A',.x=16,.y=40,.v=4,.t=0 };
    check_hit('A'); CHECK(hit==1 && chars[0].v<0 && last_effect==SFX_TYPE_HIT);
    game_logic_update(1); render(true);
    memcpy(hud_copy,(void *)AM_GPU_FB_BASE,sizeof(hud_copy));
    game_logic_update(2); render(true);
    CHECK(!memcmp(hud_copy,(void *)AM_GPU_FB_BASE,sizeof(hud_copy)));
    check_hit('Z'); CHECK(wrong==1 && last_effect==SFX_TYPE_WRONG);
    chars[0]=(struct character){ .ch='B',.x=16,.y=463,.v=5,.t=0 };
    game_logic_update(3); CHECK(miss==1 && chars[0].v==0 && last_effect==SFX_TYPE_MISS);
    CHECK(strstr(output,"Result       : PASS")!=NULL);
    CHECK(strstr(output,"Typing game finished; terminal restored.")!=NULL);
    test_ddr_backend();
    test_scene_stream();
    fprintf(stderr,"AM host tests: %u checks, PASS\n",checks);
    return 0;
}
