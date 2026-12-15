#include "sys.h"
#include "ddr_video.h"
#include "mario/api.h"
#include <am-graphics.h>
#include "am/include/nexysa7.h"

/* DDR application entry, AM input and direct two-slot graphics.
 * The module owns 0x86000000..0x867fffff while running.
 * Native 256x240 output is displayed at exact 2x scale in 800x600.
 * Each source pixel becomes one 32-bit pair on two screen lines. */
static volatile uint32_t *const video=(volatile uint32_t *)DDR_VIDEO_BASE;
static unsigned target;
static int visible;
static uint32_t stamp(void) {return *(volatile uint32_t *)TIMER_LOW_ADDR;}
static AM_INPUT_KEYBRD_T key_event(void) {
    AM_INPUT_KEYBRD_T ev;
    ioe_read(AM_INPUT_KEYBRD,&ev);
    return ev;
}
static int wait_video(void) {
    uint32_t start=stamp();
    while(video[5]&2u) if(stamp()-start>250000u) return 0;
    return 1;
}
static int present(const uint8_t *pixels,const uint8_t *previous,const uint16_t *palette)
{
    if(!(video[5]&1u) || !wait_video()) return 0;
    if(visible && video[13]==target) return 0;
    volatile uint32_t *fb=(volatile uint32_t *)(uintptr_t)
        (DDR_VIDEO_DEFAULT_FB+target*DDR_VIDEO_SLOT_BYTES);
    for(unsigned y=0;y<240;y++) {
        volatile uint32_t *upper=fb+(60u+y*2u)*512u+72u;
        volatile uint32_t *lower=upper+512u;
        for(unsigned x=0;x<256;x++) {
            unsigned at=y*256u+x;
            if(previous && pixels[at]==previous[at]) continue;
            uint32_t c=palette[pixels[at]&63u],pair=c|(c<<16);
            upper[x]=lower[x]=pair;
        }
    }
#ifdef __riscv
    __asm__ volatile("fence rw,rw" ::: "memory");
#endif
    uint32_t before=video[14],start=stamp();
    video[10]=target;
    video[visible?11:0]=1;
    while(video[14]==before || (video[5]&6u)!=4u) {
        if(stamp()-start>250000u) return 0;
    }
    if(video[13]!=target) return 0;
    visible=1;target^=1u;return 1;
}

/* 0x44 bit6 is advertised only by bitstreams with AXI framebuffer fill. */
static int clear_slot(unsigned slot)
{
    if(video[17]&1u) return 0;
    video[17]=0x4a000000u|slot;
    uint32_t start=stamp();
    while(video[17]&1u) if(stamp()-start>250000u) return 0;
    return !(video[17]&2u);
}

void mario_run(unsigned interval)
{
    const volatile uint32_t *head=(volatile uint32_t *)MARIO_HEADER;
    if((ddr_video_status()&7u)!=1u) {putstr("Mario: DDR unavailable or display busy.\n");return;}
    if(head[0]!=MARIO_ABI || head[1]<40976u || head[1]>0x100000u ||
       head[2]!=MARIO_IMAGE || head[3]!=MARIO_LIMIT) {
        putstr("Mario: load software/mario/load.tcl via JTAG first.\n");return;
    }
    if(console_uart_selected()) putstr("UART controls are key pulses; PS/2 supports held keys.\n");
    putstr("Mario: arrows/WASD move; J/Z/Space jump; K/X run; Enter starts; Esc/Q exits.\n");
    console_app_save();am_platform_begin();
    uint32_t save0=video[4],save1=video[8],slot=video[10];
    int result=-4;
    if(!am_graphics_end()) goto restore;
    target=0;visible=0;
    video[4]=DDR_VIDEO_DEFAULT_FB;video[8]=DDR_VIDEO_DEFAULT_FB+DDR_VIDEO_SLOT_BYTES;
    /* Clear the two borders once. Module first frames cover the game rectangle. */
    if(video[17]&64u) {
        if(!clear_slot(0) || !clear_slot(1)) goto restore;
    } else for(unsigned s=0;s<2;s++) {
        volatile uint32_t *fb=(volatile uint32_t *)(uintptr_t)(DDR_VIDEO_DEFAULT_FB+s*DDR_VIDEO_SLOT_BYTES);
        for(unsigned y=0;y<600;y++) for(unsigned x=0;x<400;x++) {
            if(y<60 || y>=540 || x<72 || x>=328) fb[y*512u+x]=0;
        }
    }
    mario_api api={MARIO_ABI,stamp,key_event,present,putch,
                   (uint32_t)console_uart_selected(),0,interval};
#ifdef __riscv
    __asm__ volatile("fence rw,rw" ::: "memory");
    *(volatile uint32_t *)0x00a00004u=3u;
    __asm__ volatile(".word 0x0000100f" ::: "memory");
    result=((int (*)(const mario_api *))(uintptr_t)MARIO_IMAGE)(&api);
#endif
restore:
    if(am_platform_end()) {video[4]=save0;video[8]=save1;video[10]=slot;}
    else result=-5;
    console_app_restore();
    putstr("Mario returned, status ");print_int(result);putch(10);
}
