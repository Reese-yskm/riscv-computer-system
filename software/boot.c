#include "sys.h"
#include "ddr_video.h"
#include "am_apps.h"
#include "launcher.h"

/* ============================================================
 * 开场资源由 JTAG 预装，数据包 0x80000000 起，索引和声音走不可缓存区。
 * CPU 常驻 BRAM，仅负责换页及填充声音队列。前两帧分别初始化两个槽，
 * 后面的每一帧均相对同一槽的上一幅图编码，不能直接跳过差分包。
 * ============================================================ */
static volatile uint32_t *const video=(volatile uint32_t *)DDR_VIDEO_BASE;
static const volatile uint32_t *const index_page=(volatile uint32_t *)0x87f00000u;
static const volatile uint32_t *const pcm=(volatile uint32_t *)0x87c00000u;
enum { MODE=0, STATUS=5, SLOT=10, FRONT=13, SEQ=14,
       START=17, SOUND=18, CONTROL=19, PLAYED=20 };
enum { INTRO=60, FRAMES=450, SAMPLES=1323000, STEP=2940 };
static unsigned cursor;
static int feeding,leave,playing;
static int started,new_terminal;
static uint32_t now(void) { return *(volatile uint32_t *)TIMER_LOW_ADDR; }

static int input(void)
{
    int key=get_key_event();
    uint8_t byte;
    int serial=uart_try_get(&byte);
    if(!console_uart_selected()) return key;
    uint32_t stamp=now();
    return serial?serial_key_event(byte,stamp):serial_key_poll(stamp);
}

/* Consume the triggering make/break or UART CRLF before handing off. */
static void discard_input(void)
{
    uint32_t start=now();
    while(now()-start<30000u) { (void)get_key_event();uart_discard_rx(); }
    serial_keys_reset();
}

static void pump(void)
{
    /* 一次只填少量样本，避免按键、换页和超时处理被长循环阻塞。 */
    if(feeding) for(unsigned i=0;i<16u && cursor<SAMPLES/2u && !(video[START]&4u);++i)
        video[SOUND]=pcm[cursor++];
    if(playing && input()) leave=1;
}

static int play_frame(unsigned i,unsigned slot)
{
    uint32_t offset=index_page[8u+i];
    if((offset&511u) || offset>=index_page[1]) return 0;
    uint32_t begin=now();
    if(video[START]&1u) return 0;
    video[START]=(DDR_MEMORY_BASE+offset)|slot;
    while(video[START]&1u) {
        pump();
        if(now()-begin>500000u) return 0;
    }
    return !(video[START]&2u);
}

static int commit(unsigned slot,int enable)
{
    uint32_t begin=now(),seq=video[SEQ];
    if(video[STATUS]&2u) return 0;
    __asm__ volatile("fence rw,rw" ::: "memory");
    video[SLOT]=slot;
    video[MODE]=enable?1u:0u;
    while(video[SEQ]==seq || (video[STATUS]&6u)!=(enable?4u:0u)) {
        pump();
        if(now()-begin>250000u) return 0;
    }
    return video[FRONT]==slot;
}

static int replay(int opening)
{
    uint32_t epoch=0;
    unsigned first=opening?0u:INTRO;
    unsigned slot=(video[STATUS]&4u)?video[FRONT]^1u:0u;
    for(unsigned i=first;i<INTRO+FRAMES && !leave;++i,slot^=1u) {
        if(!play_frame(i,slot)) return 0;
        if(i==INTRO && !leave) {
            feeding=1;cursor=0;
            for(unsigned k=0;k<32;k++) pump();
        }
        uint32_t begin=now();
        if(opening && i && i<=INTRO) {
            while(!leave && now()-epoch<i*1000000u/15u) pump();
        } else if(i>INTRO) {
            while(!leave && video[PLAYED]<(i-INTRO)*STEP) {
                pump();
                if(now()-begin>500000u) return 0;
            }
        }
        if(leave) break;
        if(!commit(slot,1)) return 0;
        if(i==first) epoch=now();
        if(i==INTRO) video[CONTROL]=1;
        pump();
    }
    /* Let the final frame and its audio finish before opening the menu. */
    uint32_t begin=now();
    while(!leave && video[PLAYED]<SAMPLES) {
        pump();
        if(now()-begin>500000u) return 0;
    }
    return 1;
}

static int stop_display(void)
{
    if(video[STATUS]&2u) return 0;
    return !(video[STATUS]&4u) || commit(video[FRONT],0);
}

static int menu(unsigned *selected,int *console_saved)
{
    int shown[2]={-1,-1};
    unsigned slot=(video[STATUS]&4u)?video[FRONT]^1u:0u;
    /* The first wallpaper frame is independently encoded. Use it in both
     * slots so changing selection never alternates between nearby frames. */
    if(!play_frame(INTRO,slot)) return -1;
    launcher_draw(slot,*selected,-1);
    shown[slot]=(int)*selected;
    if(!commit(slot,1)) return -1;
    /* Stop NES only after the replacement desktop is already scanning. */
    if(!mario_desktop_finish()) return -1;
    /* The character layer can be restored once the desktop is scanning. */
    if(*console_saved) { console_app_restore();*console_saved=0; }
    slot^=1u;

    for(;;) {
        int key=input();
        if(key==27 || key=='q' || key=='Q') return LAUNCH_COUNT;
        if(key=='\n') return (int)*selected;
        if(key!=KEY_LEFT && key!=KEY_RIGHT) continue;
        if(key==KEY_RIGHT) *selected=(*selected+1u)%LAUNCH_COUNT;
        else *selected=(*selected+LAUNCH_COUNT-1u)%LAUNCH_COUNT;
        if(shown[slot]<0 && !play_frame(INTRO,slot)) return -1;
        launcher_draw(slot,*selected,shown[slot]);
        shown[slot]=(int)*selected;
        if(!commit(slot,1)) return -1;
        slot^=1u;
    }
}

static void launcher_about(void)
{
    console_clear();
    show_about();
    putstr("\nPress any key to return to the launcher.\n");
    while(!input()) { }
    /* Keep About on the character layer until menu() commits the desktop. */
}

static int pack_ready(void)
{
    return index_page[0]==0x31534f4du && index_page[1] && index_page[1]<=0x07000000u &&
        index_page[2]==INTRO && index_page[3]==FRAMES && index_page[4]==SAMPLES &&
        index_page[5]==15u && index_page[6]==44100u && index_page[7]==1u;
}

static void show_scene(int opening)
{
    if((video[STATUS]&7u)!=1u) { putstr("Boot: DDR not ready or display busy.\n");return; }
    if(!pack_ready()) { putstr("Boot: load the MyOS pack via JTAG first.\n");return; }
    started=1;
    uint32_t save0=video[4],save1=video[8],saved=video[SLOT];
    video[4]=DDR_VIDEO_DEFAULT_FB;
    video[8]=DDR_VIDEO_DEFAULT_FB+DDR_VIDEO_SLOT_BYTES;
    unsigned selected=LAUNCH_TERMINAL;
    int choice=-1, sound_error=0, ok=1, console_saved=0;
    launcher_notice(0);
    discard_input();
    while(ok) {
        if(opening>=0) {
            playing=1;feeding=leave=0;
            video[CONTROL]=0;
            ok=replay(opening);
            sound_error|=(video[START]&16u)!=0u;
            video[CONTROL]=0;
            playing=feeding=0;
            discard_input();
        }
        opening=0;

        while(ok) {
            video[4]=DDR_VIDEO_DEFAULT_FB;
            video[8]=DDR_VIDEO_DEFAULT_FB+DDR_VIDEO_SLOT_BYTES;
            choice=menu(&selected,&console_saved);
            if(choice==LAUNCH_TERMINAL) keyboard_consume_enter();
            discard_input();
            if(choice==LAUNCH_COUNT) break;
            if(choice==LAUNCH_TYPING || choice==LAUNCH_ABOUT || choice==LAUNCH_MARIO) {
                console_app_save_and_hide();
                console_saved=1;
            }
            if(choice==LAUNCH_MARIO) {
                int result=mario_run_desktop();
                launcher_notice(result==1?0:result==0?"LOAD NES CARTRIDGE FIRST":"NES START FAILED");
                discard_input();
                continue;
            }
            launcher_notice(0);
            /* Clear the hidden character layer before revealing a new terminal. */
            if(choice==LAUNCH_TERMINAL) console_clear();
            ok=stop_display() && choice>=0;
            if(!ok || choice==LAUNCH_TERMINAL) goto restore;
            if(choice==LAUNCH_MAZE) maze_run();
            else if(choice==LAUNCH_TYPING) {
                if(!am_launch_typing_desktop()) { ok=0;goto restore; }
            }
            else launcher_about();
            ok=(video[STATUS]&7u)==1u;
            discard_input();
        }
    }

restore:
    if(!stop_display()) ok=0;
    if(console_saved) console_app_restore();
    if(!(video[STATUS]&2u)) {
        video[4]=save0;video[8]=save1;video[SLOT]=saved;
    }
    if(!ok) putstr("Boot: DMA or frame timeout.\n");
    if(sound_error) putstr("Boot: audio underrun.\n");
    if(ok && choice==LAUNCH_TERMINAL) new_terminal=1;
}

void boot_show(void) { show_scene(1); }
void desktop_show(void) { show_scene(-1); }

int desktop_take_new_terminal(void)
{
    int pending=new_terminal;
    new_terminal=0;
    return pending;
}

/* The JTAG loader publishes the pack signature after the resources are ready. */
void boot_button_poll(void)
{
    static unsigned previous,latched;
    static uint32_t changed,checked;
    uint32_t stamp=now();
    unsigned down=video[START]&32u;
    if(down!=previous) { previous=down;changed=stamp; }
    if(latched!=down && stamp-changed>=20000u) {
        latched=down;
        if(down) { boot_show();return; }
    }
    if(!started && stamp-checked>=100000u) {
        checked=stamp;
        if((video[STATUS]&7u)==1u && pack_ready()) boot_show();
    }
}
