#include "sys.h"
#include "ddr_video.h"

/* ============================================================
 * 开场资源由 JTAG 预装，数据包 0x80000000 起，索引和声音走不可缓存区。
 * CPU 常驻 BRAM，仅负责换页及填充声音队列。前两帧分别初始化两个槽，
 * 后面的每一帧均相对同一槽的上一幅图编码，不能直接跳过差分包。
 * ============================================================ */
static volatile uint32_t *const video=(volatile uint32_t *)DDR_VIDEO_BASE;
static const volatile uint32_t *const index_page=(volatile uint32_t *)0x87f00000u;
static const volatile uint32_t *const pcm=(volatile uint32_t *)0x87c00000u;
enum { MODE=0, STATUS=5, SLOT=10, COMMIT=11, FRONT=13, SEQ=14,
       START=17, SOUND=18, CONTROL=19, PLAYED=20 };
enum { INTRO=60, FRAMES=450, SAMPLES=1323000, STEP=2940 };
static unsigned cursor;
static int feeding,leave;
static uint32_t now(void) { return *(volatile uint32_t *)TIMER_LOW_ADDR; }

static void pump(void)
{
    /* 一次只填少量样本，避免按键、换页和超时处理被长循环阻塞。 */
    if(feeding) for(unsigned i=0;i<16u && !(video[START]&4u);++i) {
        video[SOUND]=pcm[cursor++];
        if(cursor==SAMPLES/2u) cursor=0;
    }
    uint8_t c;
    int key=get_key_event();
    int uart=uart_try_get(&c);
    if(console_uart_selected()?uart:key) leave=1;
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
    video[SLOT]=slot;
    video[MODE]=enable?1u:0u;
    while(video[SEQ]==seq || (video[STATUS]&6u)!=(enable?4u:0u)) {
        pump();
        if(now()-begin>250000u) return 0;
    }
    return video[FRONT]==slot;
}

static int replay(void)
{
    uint32_t epoch=0,cycle=0;
    for(unsigned n=0;!leave;n++) {
        unsigned slot=n&1u;
        unsigned i=n<INTRO?n:INTRO+(n-INTRO)%FRAMES;
        if(!play_frame(i,slot)) return 0;
        if(i==INTRO && !feeding) {
            feeding=1;cursor=0;
            for(unsigned k=0;k<32;k++) pump();
        }
        uint32_t begin=now();
        if(n && n<=INTRO) {
            while(!leave && now()-epoch<n*1000000u/15u) pump();
        } else if(n>INTRO) {
            /* 以实际播放的样本数为准。循环时只移动基准，不重启音频。 */
            if(i==INTRO) cycle+=SAMPLES;
            while(!leave && (int32_t)(video[PLAYED]-cycle-(i-INTRO)*STEP)<0) {
                pump();
                if(now()-begin>500000u) return 0;
            }
        }
        if(leave) break;
        if(!commit(slot,1)) return 0;
        if(!n) epoch=now();
        if(n==INTRO) video[CONTROL]=1;
        pump();
    }
    return 1;
}

void boot_show(void)
{
    if((video[STATUS]&7u)!=1u) { putstr("Boot: DDR not ready or display busy.\n");return; }
    if(index_page[0]!=0x31534f4du || !index_page[1] || index_page[1]>0x07000000u ||
       index_page[2]!=INTRO || index_page[3]!=FRAMES || index_page[4]!=SAMPLES ||
       index_page[5]!=15u || index_page[6]!=44100u || index_page[7]!=1u) {
        putstr("Boot: load the MyOS pack via JTAG first.\n");return;
    }
    uint32_t save0=video[4],save1=video[8],saved=video[SLOT];
    video[4]=DDR_VIDEO_DEFAULT_FB;
    video[8]=DDR_VIDEO_DEFAULT_FB+DDR_VIDEO_SLOT_BYTES;
    video[CONTROL]=0;
    feeding=leave=0;
    uart_discard_rx();serial_keys_reset();
    int ok=replay();
    uint32_t sound_error=video[START]&16u;
    feeding=0;video[CONTROL]=0;
    if((video[STATUS]&6u) && !commit(video[FRONT],0)) ok=0;
    if(!(video[STATUS]&2u)) {
        video[4]=save0;video[8]=save1;video[SLOT]=saved;
    }
    /* 清除同次按键的释放码以及串口 CR/LF、方向键尾字节。 */
    uint32_t t=now();
    while(now()-t<30000u) pump();
    serial_keys_reset();uart_discard_rx();
    if(!ok) putstr("Boot: DMA or frame timeout.\n");
    if(sound_error) putstr("Boot: audio underrun.\n");
}

/* 按下 BTND 直接重播。原字符显存、编辑行和历史记录保持不变。 */
void boot_button_poll(void)
{
    static unsigned previous,latched;
    static uint32_t changed;
    unsigned down=video[START]&32u;
    if(down!=previous) { previous=down;changed=now(); }
    if(latched!=down && now()-changed>=20000u) {
        latched=down;
        if(down) boot_show();
    }
}
