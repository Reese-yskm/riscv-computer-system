/* 软件模块 | gpu.c | 实现 AM 图形输出 */
#include "nexysa7.h"
#include "sys.h"
#include "ddr_video.h"
#include <am-graphics.h>
#include <klib.h>

/* ============================================================
 * AM 绘图后端：优先 DDR 800×600 / RGB444，未校准时使用原 640×480。
 * 应用仍提交 0x00RRGGBB，平台转换为物理像素，不分配整帧 DMEM。
 *
 * 三槽同步轮转：绘图同时写两个后台，sync 等待帧边界确认；
 * 随后只复制脏行跨度到刚释放的旧前台，让增量绘图跨槽保持一致。
 * 前台与在途帧不写入；脏跨度数组共 2400 字节，不逐帧全屏复制。
 * 这不是异步帧队列，也不承诺 CPU 全屏绘图达到显示刷新率。
 * ============================================================ */
#define GPU_WAIT_US 250000u
static bool ddr_backend,probed,prepared,visible,gpu_fault;
static unsigned int front_slot;
static uint16_t dirty_left[DDR_VIDEO_HEIGHT],dirty_right[DDR_VIDEO_HEIGHT];
static bool dirty, scene_pending, maze_scan_2x;
enum { MAZE_SCALE_REG=0x84u, MAZE_SCALE_SIGNATURE=0x4d5a3200u };
static uint16_t colors[16];
static unsigned int color_count;
static uint32_t previous_rgb;
static uint8_t previous_index;
static int cached;

static uint32_t video_read(unsigned offset)
{
#ifdef AM_HOST_TEST
    extern uint32_t am_host_video_read(unsigned offset);
    return am_host_video_read(offset);
#else
    return *(volatile uint32_t *)(uintptr_t)(DDR_VIDEO_BASE+offset);
#endif
}
static void video_write(unsigned offset,uint32_t value)
{
#ifdef AM_HOST_TEST
    extern void am_host_video_write(unsigned offset,uint32_t value);
    am_host_video_write(offset,value);
#else
    *(volatile uint32_t *)(uintptr_t)(DDR_VIDEO_BASE+offset)=value;
#endif
}
static void poll_frame(void)
{
#ifdef AM_HOST_TEST
    extern void am_host_video_poll(void);
    am_host_video_poll();
#endif
}
static void order_writes(void)
{
#ifdef __riscv
    __asm__ volatile("fence rw,rw" ::: "memory");
#else
    __asm__ volatile("" ::: "memory");
#endif
}
static uint32_t slot_base(unsigned slot)
{
    return DDR_VIDEO_DEFAULT_FB+slot*DDR_VIDEO_SLOT_BYTES;
}
static void store_ddr(unsigned slot,unsigned offset,uint32_t value,unsigned bytes)
{
#ifdef AM_HOST_TEST
    extern void am_host_gpu_store(unsigned slot,unsigned offset,uint32_t value,unsigned bytes);
    am_host_gpu_store(slot,offset,value,bytes);
#else
    uintptr_t address=(uintptr_t)(slot_base(slot)+offset);
    if(bytes==4u) *(volatile uint32_t *)address=value;
    else *(volatile uint16_t *)address=(uint16_t)value;
#endif
}
static uint32_t load_ddr(unsigned slot,unsigned offset)
{
    return *(volatile uint32_t *)(uintptr_t)(slot_base(slot)+offset);
}
static bool wait_idle(void)
{
    uint32_t start=*(volatile uint32_t *)TIMER_LOW_ADDR;
    while(video_read(0x14u)&2u) {
        poll_frame();
        if((uint32_t)(*(volatile uint32_t *)TIMER_LOW_ADDR-start)>=GPU_WAIT_US) {
            gpu_fault=true;return false;
        }
    }
    return true;
}
static bool wait_commit(unsigned slot,bool enable,uint32_t sequence)
{
    uint32_t start=*(volatile uint32_t *)TIMER_LOW_ADDR;
    for(;;) {
        uint32_t status=video_read(0x14u);
        if(!(status&2u) && ((status&4u)!=0u)==enable && video_read(0x38u)!=sequence &&
           video_read(0x34u)==slot && (!enable || video_read(0x30u)==slot_base(slot)))
            return true;
        poll_frame();
        if((uint32_t)(*(volatile uint32_t *)TIMER_LOW_ADDR-start)>=GPU_WAIT_US) {
            gpu_fault=true;return false;
        }
    }
}
void am_gpu_probe(void)
{
    if(prepared || visible) return;
    ddr_backend=(video_read(0x14u)&1u)!=0u;
    probed=true;
}
bool am_graphics_is_ddr(void)
{
    if(!probed) am_gpu_probe();
    return ddr_backend;
}
void am_gpu_config(AM_GPU_CONFIG_T *config)
{
    bool ddr=am_graphics_is_ddr();
    *config=(AM_GPU_CONFIG_T){.present=true,.has_accel=false,
        .width=ddr?800:640,.height=ddr?600:480,
        .vmemsz=ddr?(int)DDR_VIDEO_FRAME_BYTES:640*480};
}
bool am_graphics_ok(void) { return !gpu_fault; }
bool am_gpu_ready(void)
{
    if(gpu_fault) return false;
    return !am_graphics_is_ddr() || (video_read(0x14u)&3u)==1u;
}
static uint16_t rgb444(uint32_t rgb)
{
    return (uint16_t)(((rgb>>12)&0xf00u)|((rgb>>8)&0xf0u)|((rgb>>4)&15u));
}
void am_gpu_reset(void)
{
    static const uint32_t initial[4]={0x000000u,0x2a0a29u,0xeeeeeeu,0x00cc33u};
    for(unsigned int i=0;i<4u;++i) {
        colors[i]=rgb444(initial[i]);
        *(volatile uint32_t *)(AM_GPU_PALETTE+i*4u)=colors[i];
    }
    color_count=4u;cached=0;
}
static uint8_t color_index(uint32_t rgb)
{
    if(cached && rgb==previous_rgb) return previous_index;
    uint16_t value=rgb444(rgb);
    unsigned int best=0,distance=0xffffffffu;
    for(unsigned int i=0;i<color_count;++i) {
        if(colors[i]==value) { best=i;distance=0;break; }
        int dr=(int)((colors[i]>>8)&15u)-(int)((value>>8)&15u);
        int dg=(int)((colors[i]>>4)&15u)-(int)((value>>4)&15u);
        int db=(int)(colors[i]&15u)-(int)(value&15u);
        unsigned int d=(unsigned int)(dr*dr+dg*dg+db*db);
        if(d<distance) { distance=d;best=i; }
    }
    if(distance && color_count<16u) {
        best=color_count++;colors[best]=value;
        *(volatile uint32_t *)(AM_GPU_PALETTE+best*4u)=value;
    }
    previous_rgb=rgb;previous_index=(uint8_t)best;cached=1;
    return (uint8_t)best;
}
static void clear_damage(void)
{
    for(unsigned y=0;y<DDR_VIDEO_HEIGHT;++y) { dirty_left[y]=800;dirty_right[y]=0; }
    dirty=false;scene_pending=false;
}
static bool fast_clear(unsigned slot,uint16_t pixel)
{
    if(video_read(0x44u)&1u) return false;
    video_write(0x44u,0x4a000000u|((uint32_t)pixel<<2)|slot);
    uint32_t start=*(volatile uint32_t *)TIMER_LOW_ADDR;
    while(video_read(0x44u)&1u) {
        if((uint32_t)(*(volatile uint32_t *)TIMER_LOW_ADDR-start)>=GPU_WAIT_US)
            return false;
    }
    return (video_read(0x44u)&2u)==0u;
}
bool am_graphics_end(void)
{
    /* 先确认 DDR 停止扫描，再允许上层恢复字符画面与光标。 */
    bool stopped=wait_idle();
    if(stopped && ((video_read(0)&1u) || (video_read(0x14u)&4u))) {
        unsigned slot=video_read(0x34u);
        uint32_t sequence=video_read(0x38u);
        video_write(0x28u,slot);video_write(0,0);
        stopped=wait_commit(slot,false,sequence);
    }
    *(volatile uint32_t *)AM_GPU_MODE=0;
    if(stopped) { prepared=false;visible=false; }
    return stopped;
}
bool am_graphics_prepare_color(uint32_t rgb)
{
    if(!am_graphics_end()) return false;
    gpu_fault=false;if(!probed) am_gpu_probe();front_slot=0;clear_damage();
    am_graphics_maze_scale(false);
    if(ddr_backend) {
        /* 直接写目标底色，三槽从相同内容开始；不再先清黑再绘制全屏。
         * 预备阶段尚未显示，安全地初始化全部槽位。 */
        uint32_t pixel=rgb444(rgb);
        uint32_t pair=pixel|(pixel<<16);
        bool accelerated=(video_read(0x44u)&64u)!=0u;
        for(unsigned slot=0;slot<3u;++slot) {
            video_write(slot==0u?0x10u:slot==1u?0x20u:0x24u,slot_base(slot));
            if(accelerated) {
                if(!(video_read(0x14u)&1u) || !fast_clear(slot,(uint16_t)pixel)) {
                    gpu_fault=true;return false;
                }
                continue;
            }
            for(unsigned y=0;y<DDR_VIDEO_HEIGHT;++y) {
                if(!(video_read(0x14u)&1u)) { gpu_fault=true;return false; }
                for(unsigned offset=0;offset<DDR_VIDEO_WIDTH*2u;offset+=4u)
                    store_ddr(slot,y*DDR_VIDEO_STRIDE+offset,pair,4);
            }
        }
    } else {
        am_gpu_reset();
        volatile uint8_t *fb=(volatile uint8_t *)AM_GPU_FB_BASE;
        uint8_t pixel=color_index(rgb);
        for(unsigned i=0;i<AM_GPU_PIXELS;++i) fb[i]=pixel;
    }
    prepared=true;return true;
}
bool am_graphics_prepare(void) { return am_graphics_prepare_color(0); }
int __am_gpu_init(void) { return am_graphics_prepare()?0:-1; }
static bool present(void)
{
    if(gpu_fault || !prepared) return false;
    if(!ddr_backend) {
        uint32_t before=*(volatile uint32_t *)AM_GPU_FRAME;
        uint32_t start=*(volatile uint32_t *)TIMER_LOW_ADDR;
        *(volatile uint32_t *)AM_GPU_MODE=1;visible=true;
        do {
#ifdef AM_HOST_TEST
            extern void am_host_frame_advance(void);
            am_host_frame_advance();
#endif
            if((uint32_t)(*(volatile uint32_t *)TIMER_LOW_ADDR-start)>=GPU_WAIT_US) {
                gpu_fault=true;return false;
            }
        } while(*(volatile uint32_t *)AM_GPU_FRAME==before);
        return true;
    }
    if(!(video_read(0x14u)&1u) || !wait_idle()) { gpu_fault=true;return false; }
    if(visible && !dirty && !scene_pending) return true;
    unsigned old_front=front_slot,next=(front_slot+1u)%3u;
    uint32_t sequence=video_read(0x38u);
    order_writes();video_write(0x28u,next);
    video_write(visible?0x2cu:0,1);
    if(!wait_commit(next,true,sequence)) return false;
    front_slot=next;visible=true;
    /* 两个后台已得到相同修改；确认换帧后才补齐旧前台。
     * 成对拷贝边界像素不会改变邻居，且只访问每行有效的 1600 字节。 */
    for(unsigned y=0;y<DDR_VIDEO_HEIGHT;++y) {
        unsigned begin=(unsigned)dirty_left[y]&~1u;
        unsigned end=((unsigned)dirty_right[y]+1u)&~1u;
        if(dirty_left[y]>=dirty_right[y]) continue;
        for(unsigned x=begin;x<end;x+=2u) {
            unsigned offset=y*DDR_VIDEO_STRIDE+x*2u;
            store_ddr(old_front,offset,load_ddr(front_slot,offset),4);
        }
    }
    clear_damage();return true;
}
bool am_graphics_show(void)
{
    if(!prepared && !am_graphics_prepare()) return false;
    return present();
}
void am_gpu_mode(int enabled)
{
    if(enabled) (void)am_graphics_show();else (void)am_graphics_end();
}
static void background_store(unsigned offset,uint32_t value,unsigned bytes)
{
    for(unsigned slot=0;slot<3u;++slot)
        if(slot!=front_slot) store_ddr(slot,offset,value,bytes);
}
static void scene_row(int x,int y,const uint16_t *pixels,unsigned count,bool patch)
{
    if(!prepared || gpu_fault || x<0 || (x&1) || y<0 ||
       y+1>=(ddr_backend?600:480) || x>(ddr_backend?800:640) ||
       count>(unsigned)((ddr_backend?800:640)-x)/2u) return;
    if(ddr_backend) {
        unsigned slot=(front_slot+1u)%3u;
        if(maze_scan_2x && !patch) {
            unsigned offset=(unsigned)y*DDR_VIDEO_STRIDE+(unsigned)(80+(x-80)/2)*2u;
            if(offset&2u) { store_ddr(slot,offset,*pixels++,2);offset+=2;--count; }
            for(;count>=2u;count-=2u,offset+=4,pixels+=2)
                store_ddr(slot,offset,pixels[0]|((uint32_t)pixels[1]<<16),4);
            if(count) store_ddr(slot,offset,*pixels,2);
            scene_pending=true;
            return;
        }
        unsigned offset=(unsigned)y*DDR_VIDEO_STRIDE+(unsigned)x*2u;
        for(unsigned i=0;i<count;++i,offset+=4u) {
            uint32_t pair=pixels[i]|((uint32_t)pixels[i]<<16);
            if(patch) {
                background_store(offset,pair,4);
                background_store(offset+DDR_VIDEO_STRIDE,pair,4);
            } else {
                store_ddr(slot,offset,pair,4);
                store_ddr(slot,offset+DDR_VIDEO_STRIDE,pair,4);
            }
        }
        if(patch) {
            unsigned first=(unsigned)x,last=first+2u*count;
            for(int row=y;row<=y+1;++row) {
                if(first<dirty_left[row]) dirty_left[row]=(uint16_t)first;
                if(last>dirty_right[row]) dirty_right[row]=(uint16_t)last;
            }
            dirty=true;
        } else scene_pending=true;
    } else {
        volatile uint8_t *fb=(volatile uint8_t *)AM_GPU_FB_BASE+(unsigned)y*640u+(unsigned)x;
        for(unsigned i=0;i<count;++i) {
            uint32_t c=pixels[i];
            uint8_t idx=color_index(((c&0xf00u)<<12)|((c&0xf0u)<<8)|((c&15u)<<4));
            fb[2u*i]=idx;fb[2u*i+1u]=idx;
            fb[640u+2u*i]=idx;fb[641u+2u*i]=idx;
        }
    }
}
void am_graphics_maze_scale(bool enable)
{
    maze_scan_2x=false;
    if(ddr_backend && (video_read(0x40u)&0x100u) && (video_read(MAZE_SCALE_REG)&~1u)==MAZE_SCALE_SIGNATURE) {
        video_write(MAZE_SCALE_REG,enable ? 1u : 0u);
        maze_scan_2x=enable;
    }
}
unsigned am_graphics_scene_slot(void)
{
    return ddr_backend ? (front_slot+1u)%3u : 0u;
}
void am_graphics_scene_row(int x,int y,const uint16_t *pixels,unsigned count)
{
    scene_row(x,y,pixels,count,false);
}
void am_graphics_patch_row(int x,int y,const uint16_t *pixels,unsigned count)
{
    scene_row(x,y,pixels,count,true);
}
void am_graphics_native_span(int x,int y,const uint16_t *pixels,unsigned count)
{
    int width=ddr_backend?800:640,height=ddr_backend?600:480;
    if(!prepared || gpu_fault || y<0 || y>=height || x<0 || x>=width ||
       !count || count>(unsigned)(width-x)) return;
    if(ddr_backend) {
        unsigned first=(unsigned)x,end=first+count;
        unsigned offset=(unsigned)y*DDR_VIDEO_STRIDE+first*2u;
        if(x&1) { background_store(offset,*pixels++,2); offset+=2; --count; }
        for(;count>=2u;count-=2u,offset+=4u,pixels+=2)
            background_store(offset,pixels[0]|((uint32_t)pixels[1]<<16),4);
        if(count) background_store(offset,*pixels,2);
        if(first<dirty_left[y]) dirty_left[y]=(uint16_t)first;
        if(end>dirty_right[y]) dirty_right[y]=(uint16_t)end;
        dirty=true;
    } else {
        volatile uint8_t *fb=(volatile uint8_t *)AM_GPU_FB_BASE+(unsigned)y*640u+(unsigned)x;
        for(unsigned i=0;i<count;++i) {
            uint32_t c=pixels[i];
            fb[i]=color_index(((c&0xf00u)<<12)|((c&0xf0u)<<8)|((c&15u)<<4));
        }
    }
}
void am_gpu_draw(const AM_GPU_FBDRAW_T *draw)
{
    if(gpu_fault) return;
    if(!prepared && !am_graphics_prepare()) return;
    int width=ddr_backend?800:640,height=ddr_backend?600:480;
    int x0=draw->x<0?0:draw->x,y0=draw->y<0?0:draw->y;
    int64_t right=(int64_t)draw->x+draw->w,bottom=(int64_t)draw->y+draw->h;
    int x1=right>width?width:(right<0?0:(int)right);
    int y1=bottom>height?height:(bottom<0?0:(int)bottom);
    const uint32_t *pixels=(const uint32_t *)draw->pixels;
    if(pixels && draw->w>0 && draw->h>0 && x0<x1 && y0<y1) {
        uint64_t last=(uint64_t)((int64_t)y1-1-draw->y)*(unsigned)draw->w+
            (uint64_t)((int64_t)x1-1-draw->x);
        if(last>SIZE_MAX/sizeof(*pixels)) { gpu_fault=true;return; }
        if(ddr_backend && !(video_read(0x14u)&1u)) { gpu_fault=true;return; }
        for(int y=y0;y<y1;++y) {
            size_t source=(size_t)((int64_t)y-draw->y)*(size_t)draw->w+
                (size_t)((int64_t)x0-draw->x);
            if(ddr_backend) {
                int x=x0;
                if(x&1) { background_store((unsigned)y*DDR_VIDEO_STRIDE+(unsigned)x*2u,rgb444(pixels[source++]),2);++x; }
                for(;x+1<x1;x+=2,source+=2u) {
                    uint32_t pair=(uint32_t)rgb444(pixels[source])|((uint32_t)rgb444(pixels[source+1u])<<16);
                    background_store((unsigned)y*DDR_VIDEO_STRIDE+(unsigned)x*2u,pair,4);
                }
                if(x<x1) background_store((unsigned)y*DDR_VIDEO_STRIDE+(unsigned)x*2u,rgb444(pixels[source]),2);
                if((unsigned)x0<dirty_left[y]) dirty_left[y]=(uint16_t)x0;
                if((unsigned)x1>dirty_right[y]) dirty_right[y]=(uint16_t)x1;
                dirty=true;
            } else {
                volatile uint8_t *fb=(volatile uint8_t *)AM_GPU_FB_BASE;
                for(int x=x0;x<x1;++x) fb[(unsigned)y*640u+(unsigned)x]=color_index(pixels[source++]);
            }
        }
    }
    if(draw->sync) (void)present();
}

/* 复用学长的 A～Z 字模，补充数字和标点绘制像素 HUD。 */
extern const unsigned char font[];
void am_graphics_text(int x,int y,const char *text,uint32_t fg,uint32_t bg)
{
    static const uint8_t digits[10][7]={
        {14,17,19,21,25,17,14},{4,12,4,4,4,4,14},
        {14,17,1,2,4,8,31},{30,1,1,14,1,1,30},
        {2,6,10,18,31,2,2},{31,16,16,30,1,1,30},
        {14,16,16,30,17,17,14},{31,1,2,4,8,8,8},
        {14,17,17,14,17,17,14},{14,17,17,15,1,1,14}
    };
    uint32_t tile[8*16];
    while(*text) {
        unsigned char ch=(unsigned char)*text++;
        for(int r=0;r<16;++r) for(int c=0;c<8;++c) {
            int lit=0;
            if(ch>='A' && ch<='Z') lit=(font[(ch-'A')*16+r]>>(7-c))&1;
            else if(ch>='0' && ch<='9' && r>=1 && r<15 && c>=1 && c<=5)
                lit=(digits[ch-'0'][(r-1)/2]>>(5-c))&1;
            else if(ch==':') lit=(c==3 && (r==5 || r==10));
            else if(ch=='.') lit=(c==3 && r>=13 && r<=14);
            tile[r*8+c]=lit?fg:bg;
        }
        AM_GPU_FBDRAW_T draw={ .x=x,.y=y,.pixels=tile,.w=8,.h=16,.sync=false };
        am_gpu_draw(&draw); x+=8;
    }
}
