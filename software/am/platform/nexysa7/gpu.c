#include "nexysa7.h"
#include <am-graphics.h>
#include <klib.h>

/* ============================================================
 * 标准 AM_GPU_FBDRAW：0x00RRGGBB 像素转换为 16 色索引。
 * 硬件只保存 4 位，CPU 每字节访问一个像素，避免占用 DMEM 整帧。
 * 调色板初始化为游戏常用颜色；新颜色先占空槽，满后取最近色。
 * sync 等待下一帧边沿，不表示双缓冲交换或无撕裂承诺。
 * ============================================================ */
static uint16_t colors[16];
static unsigned int color_count;
static uint32_t previous_rgb;
static uint8_t previous_index;
static int cached;
void am_gpu_mode(int enabled)
{
    *(volatile uint32_t *)AM_GPU_MODE=enabled?1u:0u;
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
    color_count=4u; cached=0;
}
int __am_gpu_init(void) { am_gpu_mode(0); am_gpu_reset(); return 0; }
static uint8_t color_index(uint32_t rgb)
{
    if(cached && rgb==previous_rgb) return previous_index;
    uint16_t value=rgb444(rgb);
    unsigned int best=0, distance=0xffffffffu;
    for(unsigned int i=0;i<color_count;++i) {
        if(colors[i]==value) { best=i; distance=0; break; }
        int dr=(int)((colors[i]>>8)&15u)-(int)((value>>8)&15u);
        int dg=(int)((colors[i]>>4)&15u)-(int)((value>>4)&15u);
        int db=(int)(colors[i]&15u)-(int)(value&15u);
        unsigned int d=(unsigned int)(dr*dr+dg*dg+db*db);
        if(d<distance) { distance=d; best=i; }
    }
    if(distance && color_count<16u) {
        best=color_count++; colors[best]=value;
        *(volatile uint32_t *)(AM_GPU_PALETTE+best*4u)=value;
    }
    previous_rgb=rgb; previous_index=(uint8_t)best; cached=1;
    return (uint8_t)best;
}
void am_gpu_draw(const AM_GPU_FBDRAW_T *draw)
{
    const uint32_t *pixels=(const uint32_t *)draw->pixels;
    int x0=draw->x<0?0:draw->x, y0=draw->y<0?0:draw->y;
    /* 先限制端点，用 64 位中间值避免恶意或错误坐标溢出。 */
    int64_t right=(int64_t)draw->x+draw->w, bottom=(int64_t)draw->y+draw->h;
    int x1=right>640?640:(right<0?0:(int)right);
    int y1=bottom>480?480:(bottom<0?0:(int)bottom);
    if(pixels && draw->w>0 && draw->h>0 && x0<x1 && y0<y1) {
        volatile uint8_t *fb=(volatile uint8_t *)AM_GPU_FB_BASE;
        for(int y=y0;y<y1;++y) for(int x=x0;x<x1;++x) {
            size_t source=(size_t)(y-draw->y)*(size_t)draw->w+(size_t)(x-draw->x);
            fb[(unsigned int)y*640u+(unsigned int)x]=color_index(pixels[source]);
        }
    }
    if(draw->sync) {
        volatile uint32_t *frame=(volatile uint32_t *)AM_GPU_FRAME;
        uint32_t before=*frame;
#ifdef AM_HOST_TEST
        extern void am_host_frame_advance(void);
        am_host_frame_advance();
#endif
        while(*frame==before) { }
    }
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
            tile[r*8+c]=lit?fg:bg;
        }
        AM_GPU_FBDRAW_T draw={ .x=x,.y=y,.pixels=tile,.w=8,.h=16,.sync=false };
        am_gpu_draw(&draw); x+=8;
    }
}

/* 板级实现隐藏在平台层，应用只使用通用显示模式扩展。 */
void am_graphics_prepare(void) { (void)__am_gpu_init(); }
void am_graphics_show(void) { am_gpu_mode(1); }
void am_graphics_end(void) { am_gpu_mode(0); }
