#include "ddr_video.h"
#include "launcher.h"

/* Keep the 16:9 wallpaper intact; the top and bottom bars use its letterbox. */
enum { TILE_WIDTH=160, TILE_TOP=525, TILE_HEIGHT=56, FOOTER_TOP=581 };
enum { INK=0xfdb, MUTED=0xda9, GOLD=0xfd8, DARK=0x213, PLUM=0x435, ACTIVE=0x645 };
extern const unsigned char font[];
static const char *notice;
void launcher_notice(const char *message) { notice=message; }

static void box(uint32_t fb,unsigned x,unsigned y,unsigned w,unsigned h,uint16_t color)
{
    for(unsigned row=y;row<y+h;++row) {
        volatile uint16_t *p=(volatile uint16_t *)(uintptr_t)
            (fb+row*DDR_VIDEO_STRIDE+x*2u);
        unsigned left=w;
        if((x&1u) && left) { *p++=color;--left; }
        volatile uint32_t *pair=(volatile uint32_t *)(uintptr_t)p;
        uint32_t two=color|((uint32_t)color<<16);
        for(unsigned i=0;i<left/2u;++i) *pair++=two;
        if(left&1u) *(volatile uint16_t *)(uintptr_t)pair=color;
    }
}

static unsigned glyph(char ch,unsigned row)
{
    static const char keys[]="bynwxrz&/";
    static const uint8_t small[][7]={
        {16,16,30,17,17,17,30},{0,17,17,15,1,17,14},
        {0,0,30,17,17,17,17},{0,0,17,17,21,21,10},
        {0,0,17,10,4,10,17},{0,0,22,25,16,16,16},
        {0,0,31,2,4,8,31},{12,18,20,8,21,18,13},
        {1,2,2,4,8,8,16}
    };
    if(ch>='A' && ch<='Z') return font[(unsigned)(ch-'A')*16u+row];
    if(row>=1u && row<=14u)
        for(unsigned i=0;keys[i];++i)
            if(keys[i]==ch) return (unsigned)small[i][(row-1u)/2u]<<2;
    return 0;
}

static void label(uint32_t fb,unsigned x,unsigned y,const char *s,unsigned scale,uint16_t color)
{
    for(;*s;++s,x+=8u*scale)
        for(unsigned row=0;row<16u;++row) {
            unsigned bits=glyph(*s,row);
            for(unsigned col=0;col<8u;++col)
                if(bits&(128u>>col)) box(fb,x+col*scale,y+row*scale,scale,scale,color);
        }
}

static void icon(uint32_t fb,unsigned x,unsigned y,unsigned item,uint16_t color)
{
    if(item==LAUNCH_TERMINAL) {
        for(unsigned j=0;j<7u;++j) {
            box(fb,x+3u+j,y+3u+j,3,2,color);
            box(fb,x+3u+j,y+15u-j,3,2,color);
        }
        box(fb,x+17u,y+16u,12,2,color);
    } else if(item==LAUNCH_MAZE) {
        box(fb,x+3u,y+1u,2,19,color); box(fb,x+3u,y+1u,23,2,color);
        box(fb,x+25u,y+1u,2,14,color); box(fb,x+15u,y+9u,12,2,color);
        box(fb,x+10u,y+6u,7,2,color); box(fb,x+10u,y+6u,2,10,color);
        box(fb,x+3u,y+18u,17,2,color); box(fb,x+18u,y+13u,2,7,color);
        box(fb,x+24u,y+17u,4,4,color);
    } else if(item==LAUNCH_TYPING) {
        box(fb,x+1u,y+2u,30,2,color); box(fb,x+1u,y+18u,30,2,color);
        box(fb,x+1u,y+4u,2,14,color); box(fb,x+29u,y+4u,2,14,color);
        for(unsigned j=0;j<6u;++j) box(fb,x+5u+j*4u,y+7u,2,2,color);
        box(fb,x+9u,y+13u,14,2,color);
    } else if(item==LAUNCH_MARIO) {
        box(fb,x+2u,y+5u,28,14,color);
        box(fb,x+7u,y+2u,18,3,color);
        box(fb,x+7u,y+10u,8,2,DARK);
        box(fb,x+10u,y+7u,2,8,DARK);
        box(fb,x+21u,y+9u,3,3,DARK);
    } else {
        static const uint8_t edge[]={6,4,3,2,1,1,0,0,0,0,0,0,0,0,1,1,2,3,4,6};
        for(unsigned j=0;j<20u;++j) {
            unsigned inset=edge[j];
            if(j==0u || j==19u) box(fb,x+6u+inset,y+j,20u-2u*inset,1,color);
            else {
                box(fb,x+6u+inset,y+j,2,1,color);
                box(fb,x+24u-inset,y+j,2,1,color);
            }
        }
        box(fb,x+15u,y+5u,2,2,color); box(fb,x+15u,y+9u,2,6,color);
        box(fb,x+13u,y+14u,6,2,color);
    }
}

static void tile(uint32_t fb,unsigned item,int selected)
{
    static const char *const names[]={"TERMINAL","TILT MAZE","TYPING","MARIO","ABOUT"};
    static const unsigned widths[]={64,72,48,40,40};
    unsigned x=item*TILE_WIDTH;
    uint16_t ink=selected?GOLD:INK;
    box(fb,x,TILE_TOP,TILE_WIDTH,TILE_HEIGHT,selected?ACTIVE:PLUM);
    if(item) box(fb,x,TILE_TOP+8u,1,40,0x546);
    icon(fb,x+(TILE_WIDTH-32u)/2u,TILE_TOP+6u,item,ink);
    label(fb,x+(TILE_WIDTH-widths[item])/2u,TILE_TOP+29u,names[item],1,ink);
    if(selected) box(fb,x+(TILE_WIDTH-46u)/2u,TILE_TOP+50u,46,2,GOLD);
}

void launcher_draw(unsigned slot,unsigned selected,int previous)
{
    uint32_t fb=DDR_VIDEO_DEFAULT_FB+slot*DDR_VIDEO_SLOT_BYTES;
    if(previous<0) {
        box(fb,0,0,800,75,DARK);
        box(fb,0,73,800,2,0x435);
        label(fb,26,21,"MyOS",2,INK);
        label(fb,694,29,"by wxr&zbn",1,MUTED);
        if(notice) label(fb,180,29,notice,1,GOLD);
        box(fb,0,FOOTER_TOP,800,600-FOOTER_TOP,DARK);
        label(fb,176,582,"LEFT / RIGHT   SELECT    ENTER   OPEN    ESC   WALLPAPER",1,MUTED);
        for(unsigned item=0;item<LAUNCH_COUNT;++item) tile(fb,item,item==selected);
    } else if((unsigned)previous!=selected) {
        tile(fb,(unsigned)previous,0);
        tile(fb,selected,1);
    }
}
