/* 软件模块 | sys.c | 封装系统设备与终端接口 */
#include "sys.h"

static volatile unsigned char * const vram=(volatile unsigned char *)VGA_START;
static volatile uint32_t * const top=(volatile uint32_t *)DISP_TOP_ROW;
static volatile uint32_t * const crow=(volatile uint32_t *)DISP_CURSOR_ROW;
static volatile uint32_t * const ccol=(volatile uint32_t *)DISP_CURSOR_COL;
static volatile uint32_t * const cctrl=(volatile uint32_t *)DISP_CURSOR_CTRL;
static volatile unsigned char * const attrs=(volatile unsigned char *)VGA_ATTR_START;
static unsigned int row, col;
static uint8_t current_attr;

/* VGA 每个字符独立保存颜色，串口只发送 ANSI 控制序列。
 * 控制序列不写入 VGA；加载器和原始密文发送不经过此函数。
 * 背景固定黑色，支持 16 种前景色，退出彩色片段后显式恢复白色。 */
void console_set_color(uint8_t color)
{
    static const char * const ansi[16]={
        "\033[0;30;40m", "\033[0;31;40m", "\033[0;32;40m", "\033[0;33;40m",
        "\033[0;34;40m", "\033[0;35;40m", "\033[0;36;40m", "\033[0;37;40m",
        "\033[0;90;40m", "\033[0;91;40m", "\033[0;92;40m", "\033[0;93;40m",
        "\033[0;94;40m", "\033[0;95;40m", "\033[0;96;40m", "\033[0;97;40m"
    };
    const char *s;
    current_attr=color & 15u;
    s=ansi[current_attr];
    while (*s) uart_put_byte((uint8_t)*s++);
}

/* 两格实色背景，VGA 和串口共用相同的色序。 */
void console_swatch(unsigned color)
{
    color &= 15u;
    unsigned code=(color<8u?40u:100u)+(color&7u);
    uart_put_byte(27); uart_put_byte('[');
    if(code>=100u) uart_put_byte('1');
    uart_put_byte((uint8_t)('0'+code/10u%10u));
    uart_put_byte((uint8_t)('0'+code%10u)); uart_put_byte('m');
    current_attr=(uint8_t)(color<<4);
    putstr("  ");
    console_set_color(CONSOLE_WHITE);
}

static void cursor_update(void)
{
    *crow=row; *ccol=col;
    *cctrl=DISP_CURSOR_ENABLE|DISP_CURSOR_BLINK;
}

void vga_init(void)
{
    unsigned int r,c;
    row=0; col=0; *top=0;
    console_set_color(CONSOLE_WHITE);
    for(r=0;r<64u;r++) for(c=0;c<128u;c++)
        { vram[r*128u+c]=' '; attrs[r*128u+c]=CONSOLE_WHITE; }
    cursor_update();
}

void console_clear(void)
{
    const char *seq="\033[2J\033[H";
    vga_init();
    while (*seq) uart_put_byte((uint8_t)*seq++);
}

static void scroll(void)
{
    unsigned int r,c;
    for(r=1;r<30u;r++) for(c=0;c<128u;c++)
        {
            uint8_t attr=attrs[r*128u+c];
            vram[(r-1u)*128u+c]=vram[r*128u+c];
            attrs[(r-1u)*128u+c]=attr;
        }
    for(c=0;c<128u;c++) { vram[29u*128u+c]=' '; attrs[29u*128u+c]=CONSOLE_WHITE; }
    row=29;
}

void vga_putch(char ch)
{
    if(ch=='\n') { col=0; ++row; }
    else if(ch=='\r') col=0;
    else if(ch=='\b') {
        if(!col && row) { --row; col=VGA_MAXCOL; }
        if(col) { --col; vram[row*128u+col]=' '; attrs[row*128u+col]=current_attr; }
    } else {
        if(col<70u) { vram[row*128u+col]=(unsigned char)ch; attrs[row*128u+col]=current_attr; }
        ++col;
        if(col>=70u) { col=0; ++row; }
    }
    if(row>=30u) scroll();
    cursor_update();
}

void putch(char ch)
{
    uart_console_putch(ch);
    vga_putch(ch);
}

void putstr(const char *s) { while(*s) putch(*s++); }

void print_int(int n)
{
    char b[12]; unsigned int v,i=0;
    if(n==0) { putch('0'); return; }
    if(n<0) { putch('-'); v=0u-(unsigned int)n; }
    else v=(unsigned int)n;
    while(v) { b[i++]=(char)('0'+v%10u); v/=10u; }
    while(i) putch(b[--i]);
}

void print_uint32(uint32_t n)
{
    char b[10];
    unsigned int i=0;
    if(n==0u) { putch('0'); return; }
    while(n) { b[i++]=(char)('0'+n%10u); n/=10u; }
    while(i) putch(b[--i]);
}

int my_strcmp(const char *a,const char *b)
{
    while(*a && *a==*b) { ++a; ++b; }
    return (int)(unsigned char)*a-(int)(unsigned char)*b;
}
int my_strncmp(const char *a,const char *b,int n)
{
    while(n>0 && *a && *a==*b) { ++a; ++b; --n; }
    if(!n) return 0;
    return (int)(unsigned char)*a-(int)(unsigned char)*b;
}
int my_atoi(const char *s)
{
    int v=0;
    if(!*s) return -1;
    for(; *s; ++s) {
        if(*s<'0' || *s>'9' || v>(INT32_MAX-(*s-'0'))/10)
            return -1;
        v=v*10+(*s-'0');
    }
    return v;
}
int calc_fib(int n)
{
    int a=0,b=1,i;
    if(n<=0) return 0;
    if(n==1) return 1;
    for(i=2;i<=n;i++) { int c=a+b; a=b; b=c; }
    return b;
}

/* 供无 M 扩展的 RV32I 编译器使用的辅助函数。 */
unsigned int __mulsi3(unsigned int a,unsigned int b)
{
    unsigned int r=0;
    while(b) { if(b&1u) r+=a; a<<=1; b>>=1; }
    return r;
}
unsigned int __udivsi3(unsigned int a,unsigned int b)
{
    unsigned int q=0,r=0; int i;
    if(!b) return 0;
    for(i=31;i>=0;i--) {
        unsigned int carry = r >> 31;
        r=(r<<1)|((a>>(unsigned int)i)&1u);
        if(carry || r>=b) { r-=b; q|=(1u<<(unsigned int)i); }
    }
    return q;
}
unsigned int __umodsi3(unsigned int a,unsigned int b)
{
    unsigned int r=0; int i;
    if(!b) return 0;
    for(i=31;i>=0;i--) {
        unsigned int carry = r >> 31;
        r=(r<<1)|((a>>(unsigned int)i)&1u);
        if(carry || r>=b) r-=b;
    }
    return r;
}
int __divsi3(int a,int b)
{
    unsigned int ua,ub,q; int neg;
    if(!b) return 0;
    neg=((a<0)!=(b<0));
    ua=a<0?0u-(unsigned int)a:(unsigned int)a;
    ub=b<0?0u-(unsigned int)b:(unsigned int)b;
    q=__udivsi3(ua,ub);
    return neg?(int)(0u-q):(int)q;
}
int __modsi3(int a,int b)
{
    unsigned int ua,ub,r;
    if(!b) return 0;
    ua=a<0?0u-(unsigned int)a:(unsigned int)a;
    ub=b<0?0u-(unsigned int)b:(unsigned int)b;
    r=__umodsi3(ua,ub);
    return a<0?(int)(0u-r):(int)r;
}

/* ============================================================
 * 编辑行绘制：VGA 直接更新字符/属性，串口使用 ANSI 相对光标。
 * 输入行按 VGA 的 70 列显式换行，串口窗口请至少保留 70 列。
 * 删除残留、跨行移动及底部滚屏统一处理，提示符不被删除。
 * ============================================================ */
static unsigned int edit_row, edit_len, edit_pos;
static void ansi_move(unsigned int n, char direction)
{
    char digits[10]; unsigned int count=0;
    if(!n) return;
    uart_put_byte(27); uart_put_byte('[');
    while(n) { digits[count++]=(char)('0'+n%10u); n/=10u; }
    while(count) uart_put_byte((uint8_t)digits[--count]);
    uart_put_byte((uint8_t)direction);
}
void console_edit_begin(void)
{
    if(col) putch('\n');
    edit_row=row; edit_len=edit_pos=0;
}
void console_edit_render(const char *text, unsigned int len, unsigned int pos)
{
    static const char prompt[]="MyOS > ";
    unsigned int old_rows=(7u+edit_len)/70u;
    unsigned int rows=(7u+len)/70u;
    unsigned int last=old_rows>rows?old_rows:rows;
    unsigned int r,c,index;
    /* 为本次新增的显示行滚屏；锚点随画面上移，不改变编辑文本。 */
    while(edit_row+last>=30u) { scroll(); --edit_row; }
    for(r=0;r<=last;++r) for(c=0;c<70u;++c) {
        uint8_t ch=' ',attr=CONSOLE_WHITE;
        index=r*70u+c;
        if(index<7u) { ch=(uint8_t)prompt[index]; attr=CONSOLE_GREEN; }
        else if(index-7u<len) ch=(uint8_t)text[index-7u];
        vram[(edit_row+r)*128u+c]=ch;
        attrs[(edit_row+r)*128u+c]=attr;
    }
    uart_put_byte('\r'); ansi_move((7u+edit_pos)/70u,'A');
    for(r=0;r<=last;++r) {
        uart_put_byte(27); uart_put_byte('['); uart_put_byte('2'); uart_put_byte('K');
        if(!r) {
            const char *p=prompt;
            console_set_color(CONSOLE_GREEN);
            while(*p) uart_put_byte((uint8_t)*p++);
            console_set_color(CONSOLE_WHITE);
        }
        for(c=r?0u:7u;c<70u;++c) {
            index=r*70u+c;
            if(index>=7u && index-7u<len) uart_put_byte((uint8_t)text[index-7u]);
        }
        if(r<last) { uart_put_byte('\r'); uart_put_byte('\n'); }
    }
    uart_put_byte('\r'); ansi_move(last-(7u+pos)/70u,'A');
    ansi_move((7u+pos)%70u,'C');
    edit_len=len; edit_pos=pos;
    row=edit_row+(7u+pos)/70u; col=(7u+pos)%70u;
    cursor_update();
}
void console_edit_finish(const char *text, unsigned int len)
{
    console_edit_render(text,len,len); putch('\n');
}

/* ============================================================
 * 应用上下文：只保存终端显示，不重新初始化历史和命令表。
 * 游戏中的临时 putch 不会破坏返回后终端原有的字符与颜色。
 * ============================================================ */
static uint8_t saved_chars[8192], saved_attrs[8192], saved_color;
static unsigned int saved_row,saved_col;
static uint32_t saved_top,saved_cursor;
void console_app_save(void)
{
    saved_row=row; saved_col=col; saved_color=current_attr;
    saved_top=*top; saved_cursor=*cctrl;
    for(unsigned int i=0;i<8192u;++i) { saved_chars[i]=vram[i]; saved_attrs[i]=attrs[i]; }
    *cctrl=0;
}
void console_app_save_and_hide(void)
{
    console_app_save();
    for(unsigned int i=0;i<8192u;++i) vram[i]=' ';
}
void console_app_restore(void)
{
    for(unsigned int i=0;i<8192u;++i) { vram[i]=saved_chars[i]; attrs[i]=saved_attrs[i]; }
    row=saved_row; col=saved_col; *top=saved_top;
    *crow=row; *ccol=col; *cctrl=saved_cursor;
    console_set_color(saved_color);
    /* 串口图形交互只显示文字；换行结束状态行，重新接收终端输出。 */
    uart_console_putch('\n');
}
