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

/* Hardware NROM launches use a separately loaded iNES image. Keep the
 * existing software emulator available on earlier bitstreams. */
enum { NES_STATUS=0x74/4, NES_CONTROL=0x78/4, NES_UPLOAD=0x7c/4, NES_PAD=0x80/4 };
static unsigned nes_button(int key)
{
    switch(key) {
    case AM_KEY_J:case AM_KEY_Z:case AM_KEY_SPACE:return 1u;
    case AM_KEY_K:case AM_KEY_X:return 2u;
    case AM_KEY_U:return 4u;
    case AM_KEY_I:case AM_KEY_RETURN:return 8u;
    case AM_KEY_W:case AM_KEY_UP:return 16u;
    case AM_KEY_S:case AM_KEY_DOWN:return 32u;
    case AM_KEY_A:case AM_KEY_LEFT:return 64u;
    case AM_KEY_D:case AM_KEY_RIGHT:return 128u;
    default:return 0;
    }
}

static int nes_try_run(int desktop)
{
    if(!(video[17]&256u)) return 0;
    const volatile uint8_t *rom=(const volatile uint8_t *)0x87e00000u;
    if(rom[0]!='N' || rom[1]!='E' || rom[2]!='S' || rom[3]!=26u) return 0;
    unsigned prg_units=rom[4], flags=rom[6];
    if((prg_units!=1u && prg_units!=2u) || rom[5]!=1u || (flags&0xfcu) || (rom[7]&0xfcu)) {
        if(!desktop) putstr("NES: expected an iNES Mapper 0 ROM with 16/32 KiB PRG and 8 KiB CHR.\n");
        return desktop?-1:1;
    }

    unsigned config=((flags&1u)<<1)|((prg_units==2u)?4u:0u);
    video[NES_CONTROL]=0;
    uint32_t started=stamp();
    while(video[NES_STATUS]&3u) {
        if(stamp()-started>250000u) { if(!desktop) putstr("NES: hardware did not stop.\n");return desktop?-1:1; }
    }
    if(!desktop) putstr("NES hardware: arrows/WASD move, J/Z/Space jump, K/X run, Enter starts, Esc/Q exits.\n");
    if(desktop) keyboard_reset_state();
    else { console_app_save();am_platform_begin(); }
    video[NES_CONTROL]=config;
    unsigned prg_bytes=prg_units*16384u;
    for(unsigned n=0;n<prg_bytes;++n) video[NES_UPLOAD]=(n<<8)|rom[16u+n];
    for(unsigned n=0;n<8192u;++n) video[NES_UPLOAD]=((32768u+n)<<8)|rom[16u+prg_bytes+n];
    video[NES_PAD]=0;
    video[NES_CONTROL]=config|1u;

    int stopped=0, timed_out=0;
    unsigned pad=0, sent=0;
    uint32_t pressed_at[8]={0};
    started=stamp();
    while(!stopped) {
        AM_INPUT_KEYBRD_T ev=key_event();
        uint32_t now=stamp();
        if(ev.keydown && (ev.keycode==AM_KEY_ESCAPE || ev.keycode==AM_KEY_Q)) stopped=1;
        unsigned button=nes_button(ev.keycode);
        if(ev.keydown) pad|=button;
        else pad&=~button;
        if(console_uart_selected()) for(unsigned i=0;i<8u;++i) {
            unsigned mask=1u<<i;
            if(ev.keydown && button==mask) pressed_at[i]=now;
            if((pad&mask) && now-pressed_at[i]>=140000u) pad&=~mask;
        }
        if(sent!=pad) { video[NES_PAD]=pad;sent=pad; }
        if(now-started>1000000u && !(video[NES_STATUS]&1u)) {
            timed_out=1;break;
        }
    }
    if(desktop) {
        /* Keep the game or the original desktop visible until menu commits. */
        video[NES_PAD]=0;
        keyboard_reset_state();
        return timed_out?-1:1;
    }
    video[NES_CONTROL]=0;
    started=stamp();
    while(video[NES_STATUS]&3u)
        if(stamp()-started>250000u) { timed_out=1;break; }
    (void)am_platform_end();
    console_app_restore();
    putstr(timed_out?"NES: video transition timed out.\n":"NES hardware returned.\n");
    return 1;
}

int mario_run_desktop(void)
{
    return nes_try_run(1);
}

int mario_desktop_finish(void)
{
    if(!(video[17]&256u)) return 1;
    video[NES_CONTROL]=0;
    uint32_t started=stamp();
    while(video[NES_STATUS]&3u)
        if(stamp()-started>250000u) return 0;
    return 1;
}

void mario_run(unsigned interval)
{
    const volatile uint32_t *head=(volatile uint32_t *)MARIO_HEADER;
    if((ddr_video_status()&7u)!=1u) {putstr("Mario: DDR unavailable or display busy.\n");return;}
    if(nes_try_run(0)) return;
    if(head[0]!=MARIO_ABI || head[1]<40976u || head[1]>0x100000u ||
       head[2]!=MARIO_IMAGE || head[3]!=MARIO_LIMIT) {
        putstr((video[17]&256u)?"NES: load a Mapper 0 cartridge via software/mario/load_nes.tcl.\n":
               "Mario: load software/mario/load.tcl via JTAG first.\n");return;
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
