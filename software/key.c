#include "sys.h"

/* PS/2 Scan Code Set 2 -> ASCII. FIFO convention from soc_defs.vh:
   HEAD is CPU-consumer pointer; TAIL is hardware-producer pointer.
   Each scan-code slot is 4 bytes at KEYBOARD_BASE+0x100. */
static int shift_down, caps_lock, break_prefix, extended_prefix;
static unsigned ctrl_down, enter_down, enter_ignored;

/* Consume repeats from the Enter press that opened the terminal. */
void keyboard_consume_enter(void) { enter_ignored|=enter_down; }

static char translate(unsigned int c, int sh)
{
    switch(c) {
    case 0x1c:return sh?'A':'a'; case 0x32:return sh?'B':'b';
    case 0x21:return sh?'C':'c'; case 0x23:return sh?'D':'d';
    case 0x24:return sh?'E':'e'; case 0x2b:return sh?'F':'f';
    case 0x34:return sh?'G':'g'; case 0x33:return sh?'H':'h';
    case 0x43:return sh?'I':'i'; case 0x3b:return sh?'J':'j';
    case 0x42:return sh?'K':'k'; case 0x4b:return sh?'L':'l';
    case 0x3a:return sh?'M':'m'; case 0x31:return sh?'N':'n';
    case 0x44:return sh?'O':'o'; case 0x4d:return sh?'P':'p';
    case 0x15:return sh?'Q':'q'; case 0x2d:return sh?'R':'r';
    case 0x1b:return sh?'S':'s'; case 0x2c:return sh?'T':'t';
    case 0x3c:return sh?'U':'u'; case 0x2a:return sh?'V':'v';
    case 0x1d:return sh?'W':'w'; case 0x22:return sh?'X':'x';
    case 0x35:return sh?'Y':'y'; case 0x1a:return sh?'Z':'z';
    case 0x16:return sh?'!':'1'; case 0x1e:return sh?'@':'2';
    case 0x26:return sh?'#':'3'; case 0x25:return sh?'$':'4';
    case 0x2e:return sh?'%':'5'; case 0x36:return sh?'^':'6';
    case 0x3d:return sh?'&':'7'; case 0x3e:return sh?'*':'8';
    case 0x46:return sh?'(':'9'; case 0x45:return sh?')':'0';
    case 0x76:return '\x1b';
    case 0x0d:return '\t'; case 0x29:return ' '; case 0x66:return '\b';
    case 0x4e:return sh?'_':'-'; case 0x55:return sh?'+':'=';
    case 0x54:return sh?'{':'['; case 0x5b:return sh?'}':']';
    case 0x5d:return sh?'|':'\\'; case 0x4c:return sh?':':';';
    case 0x52:return sh?'"':'\''; case 0x41:return sh?'<':',';
    case 0x49:return sh?'>':'.'; case 0x4a:return sh?'?':'/';
    case 0x0e:return sh?'~':'`'; default:return 0;
    }
}

int get_key_event(void)
{
    volatile uint32_t *head=(volatile uint32_t *)KEY_HEAD_ADDR;
    volatile const uint32_t *tail=(volatile const uint32_t *)KEY_TAIL_ADDR;
    uint32_t h=*head & 31u, t=*tail & 31u, code;
    if (h==t) return 0;
    code=*(volatile const uint32_t *)(KEY_BUFFER_BASE+h*4u) & 0xffu;
    *head=(h+1u)&31u;

    if (code==0xe0u) { extended_prefix=1; return 0; }
    if (code==0xf0u) { break_prefix=1; return 0; }
    if (code==0x5au) {
        unsigned enter=extended_prefix?2u:1u;
        int released=break_prefix;
        break_prefix=extended_prefix=0;
        if(released) { enter_down&=~enter;enter_ignored&=~enter;return 0; }
        enter_down|=enter;
        return enter_ignored&enter?0:'\n';
    }
    if (code==0x14u) {
        unsigned side=extended_prefix?2u:1u;
        if (break_prefix) ctrl_down&=~side; else ctrl_down|=side;
        break_prefix=0; extended_prefix=0; return 0;
    }
    if (code==0x12u || code==0x59u) {
        shift_down=!break_prefix; break_prefix=0; extended_prefix=0; return 0;
    }
    if (code==0x58u && !break_prefix) caps_lock=!caps_lock;
    if (extended_prefix) {
        int released=break_prefix;
        extended_prefix=0; break_prefix=0;
        if(released) return 0;
        switch(code) {
        case 0x6b:return KEY_LEFT; case 0x74:return KEY_RIGHT;
        case 0x75:return KEY_UP; case 0x72:return KEY_DOWN;
        case 0x71:return KEY_DELETE; default:return 0;
        }
    }
    if (break_prefix) { break_prefix=0; return 0; }
    {
        char ch=translate(code,shift_down);
        if (ctrl_down && code==0x4bu) return KEY_CLEAR;
        if (ch>='a' && ch<='z' && caps_lock) ch=(char)(ch-'a'+'A');
        else if (ch>='A' && ch<='Z' && caps_lock) ch=(char)(ch-'A'+'a');
        return ch;
    }
}

/* 加密演示仍只消费 ASCII，不把方向键事件截断成字符。 */
char get_key(void)
{
    int event=get_key_event();
    return event>0 && event<128 ? (char)event : 0;
}

/* 应用使用独立 AM 键盘解码器，返回时清除终端的瞬时前缀和 Shift。
 * Caps Lock 保留终端之前的逻辑状态，避免陈旧断码影响下一条命令。 */
void keyboard_reset_state(void)
{
    shift_down=0; ctrl_down=enter_down=enter_ignored=0; break_prefix=0; extended_prefix=0;
}
