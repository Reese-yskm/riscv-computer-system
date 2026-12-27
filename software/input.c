/* 软件模块 | input.c | 统一键盘与串口输入 */
#include "sys.h"

/* ============================================================
 * 串口按键解码：ANSI CSI/SS3 方向键、Delete 与普通字符。
 * 不支持的控制序列整体丢弃，Ctrl+L 使用 ASCII 0x0C。
 * ESC 序列超时 100 ms 后恢复；CRLF 只提交一次。
 * ============================================================ */
static unsigned int state, parameter, count;
static int ignore_lf;
static uint32_t last_byte;
void serial_keys_reset(void) { state=parameter=count=0; ignore_lf=0; }
int serial_key_poll(uint32_t now)
{
    if(!state || now-last_byte<=100000u) return 0;
    int event=state==1u?27:0;
    state=0;
    return event;
}
int serial_key_event(uint8_t byte, uint32_t now)
{
    if(state && (uint32_t)(now-last_byte)>100000u) state=0;
    last_byte=now;
    if(byte==27u) { state=1; parameter=count=0; return 0; }
    if(state==1) {
        state=(byte=='[')?2u:((byte=='O')?3u:0u);
        return 0;
    }
    if(state==2u || state==3u) {
        if(++count>16u) { state=0; return 0; }
        if(byte>='0' && byte<='9') {
            parameter=parameter<100u ? parameter*10u+(unsigned int)(byte-'0') : 999u;
            return 0;
        }
        if(byte>=0x40u && byte<=0x7eu) {
            state=0;
            if(parameter==0u || parameter==1u) {
                if(byte=='A') return KEY_UP;
                if(byte=='B') return KEY_DOWN;
                if(byte=='C') return KEY_RIGHT;
                if(byte=='D') return KEY_LEFT;
            }
            if(byte=='~' && parameter==3u) return KEY_DELETE;
        }
        return 0;
    }
    if(byte=='\n' && ignore_lf) { ignore_lf=0; return 0; }
    ignore_lf=(byte=='\r');
    if(byte=='\r' || byte=='\n') return '\n';
    if(byte==12u) return KEY_CLEAR;
    if(byte==127u || byte==8u) return '\b';
    if(byte=='\t' || (byte>=32u && byte<=126u)) return (int)byte;
    return 0;
}
