/* 软件模块 | ioe.c | 适配 AM 输入和设备查询 */
/* ============================================================
 * AM IOE：从原 am_nexys_a7 适配扩展，沿用微秒计时与键盘 FIFO。
 * IOE 采用轮询；CTE/VME/MPE、RTC、音频流和块设备尚未实现。
 * ============================================================ */
#include <am.h>
#include "sys.h"
#include "nexysa7.h"

#define KEY_OVERFLOW_ADDR (KEYBOARD_BASE + 0x08u)
#define TIMER_HIGH_ADDR   (TIMER_BASE + 0x04u)

static const uint8_t set2_key[256] = {
    [0x01]=AM_KEY_F9,
    [0x03]=AM_KEY_F5,
    [0x04]=AM_KEY_F3,
    [0x05]=AM_KEY_F1,
    [0x06]=AM_KEY_F2,
    [0x07]=AM_KEY_F12,
    [0x09]=AM_KEY_F10,
    [0x0a]=AM_KEY_F8,
    [0x0b]=AM_KEY_F6,
    [0x0c]=AM_KEY_F4,
    [0x0d]=AM_KEY_TAB,
    [0x0e]=AM_KEY_GRAVE,
    [0x11]=AM_KEY_LALT,
    [0x12]=AM_KEY_LSHIFT,
    [0x14]=AM_KEY_LCTRL,
    [0x15]=AM_KEY_Q,
    [0x16]=AM_KEY_1,
    [0x1a]=AM_KEY_Z,
    [0x1b]=AM_KEY_S,
    [0x1c]=AM_KEY_A,
    [0x1d]=AM_KEY_W,
    [0x1e]=AM_KEY_2,
    [0x21]=AM_KEY_C,
    [0x22]=AM_KEY_X,
    [0x23]=AM_KEY_D,
    [0x24]=AM_KEY_E,
    [0x25]=AM_KEY_4,
    [0x26]=AM_KEY_3,
    [0x29]=AM_KEY_SPACE,
    [0x2a]=AM_KEY_V,
    [0x2b]=AM_KEY_F,
    [0x2c]=AM_KEY_T,
    [0x2d]=AM_KEY_R,
    [0x2e]=AM_KEY_5,
    [0x31]=AM_KEY_N,
    [0x32]=AM_KEY_B,
    [0x33]=AM_KEY_H,
    [0x34]=AM_KEY_G,
    [0x35]=AM_KEY_Y,
    [0x36]=AM_KEY_6,
    [0x3a]=AM_KEY_M,
    [0x3b]=AM_KEY_J,
    [0x3c]=AM_KEY_U,
    [0x3d]=AM_KEY_7,
    [0x3e]=AM_KEY_8,
    [0x41]=AM_KEY_COMMA,
    [0x42]=AM_KEY_K,
    [0x43]=AM_KEY_I,
    [0x44]=AM_KEY_O,
    [0x45]=AM_KEY_0,
    [0x46]=AM_KEY_9,
    [0x49]=AM_KEY_PERIOD,
    [0x4a]=AM_KEY_SLASH,
    [0x4b]=AM_KEY_L,
    [0x4c]=AM_KEY_SEMICOLON,
    [0x4d]=AM_KEY_P,
    [0x4e]=AM_KEY_MINUS,
    [0x52]=AM_KEY_APOSTROPHE,
    [0x54]=AM_KEY_LEFTBRACKET,
    [0x55]=AM_KEY_EQUALS,
    [0x58]=AM_KEY_CAPSLOCK,
    [0x59]=AM_KEY_RSHIFT,
    [0x5a]=AM_KEY_RETURN,
    [0x5b]=AM_KEY_RIGHTBRACKET,
    [0x5d]=AM_KEY_BACKSLASH,
    [0x66]=AM_KEY_BACKSPACE,
    [0x76]=AM_KEY_ESCAPE,
    [0x78]=AM_KEY_F11,
    [0x83]=AM_KEY_F7,
};
static const uint8_t extended_key[256] = {
    [0x11]=AM_KEY_RALT,
    [0x14]=AM_KEY_RCTRL,
    [0x2f]=AM_KEY_APPLICATION,
    [0x69]=AM_KEY_END,
    [0x6b]=AM_KEY_LEFT,
    [0x6c]=AM_KEY_HOME,
    [0x70]=AM_KEY_INSERT,
    [0x71]=AM_KEY_DELETE,
    [0x72]=AM_KEY_DOWN,
    [0x74]=AM_KEY_RIGHT,
    [0x75]=AM_KEY_UP,
    [0x7a]=AM_KEY_PAGEDOWN,
    [0x7d]=AM_KEY_PAGEUP,
};

static bool release_prefix;
static bool extended_prefix;
static unsigned int pause_bytes;

static uint64_t timer_uptime(void)
{
    volatile const uint32_t *high = (volatile const uint32_t *)TIMER_HIGH_ADDR;
    volatile const uint32_t *low = (volatile const uint32_t *)TIMER_LOW_ADDR;
    uint32_t before, after, lower;
    do {
        before = *high;
        lower = *low;
        after = *high;
    } while (before != after);
    return ((uint64_t)after << 32) | lower;
}

static AM_INPUT_KEYBRD_T ps2_read(void)
{
    volatile uint32_t *head = (volatile uint32_t *)KEY_HEAD_ADDR;
    volatile const uint32_t *tail = (volatile const uint32_t *)KEY_TAIL_ADDR;
    volatile const uint32_t *buffer = (volatile const uint32_t *)KEY_BUFFER_BASE;
    volatile uint32_t *errors = (volatile uint32_t *)KEY_OVERFLOW_ADDR;
    const uint32_t mask = KEY_FIFO_DEPTH - 1u;
    uint32_t position = *head & mask;
    uint32_t end = *tail & mask;
    uint32_t pending_errors = *errors;

    if (pending_errors != 0u) {
        release_prefix = false;
        extended_prefix = false;
        pause_bytes = 0;
        *head = end;
        *errors = pending_errors;
        return (AM_INPUT_KEYBRD_T){ .keycode = AM_KEY_NONE };
    }
    while (position != end) {
        uint8_t code = (uint8_t)buffer[position];
        position = (position + 1u) & mask;
        *head = position;
        if (pause_bytes != 0) {
            --pause_bytes;
            continue;
        }
        if (code == 0xe1u) {
            pause_bytes = 7;
            release_prefix = false;
            extended_prefix = false;
            continue;
        }
        if (code == 0xe0u) {
            extended_prefix = true;
            continue;
        }
        if (code == 0xf0u) {
            release_prefix = true;
            continue;
        }

        int key = extended_prefix ? extended_key[code] : set2_key[code];
        bool down = !release_prefix;
        release_prefix = false;
        extended_prefix = false;
        if (key != AM_KEY_NONE)
            return (AM_INPUT_KEYBRD_T){ .keydown = down, .keycode = key };
    }
    return (AM_INPUT_KEYBRD_T){ .keycode = AM_KEY_NONE };
}

/* PS/2 保留按下/松开语义；串口普通字符提供一次按下事件。
 * SW15 沿用终端来源选择，另一路持续排空，不混用两路输入。 */
static AM_INPUT_KEYBRD_T keyboard_read(void)
{
    AM_INPUT_KEYBRD_T ps2=ps2_read();
    uint8_t byte=0;
    int valid=uart_try_get(&byte);
    if(!console_uart_selected()) return ps2;
    if(!valid) return (AM_INPUT_KEYBRD_T){ .keycode=AM_KEY_NONE };
    int key=AM_KEY_NONE;
    static const uint8_t letters[26]={
        AM_KEY_A,AM_KEY_B,AM_KEY_C,AM_KEY_D,AM_KEY_E,AM_KEY_F,AM_KEY_G,
        AM_KEY_H,AM_KEY_I,AM_KEY_J,AM_KEY_K,AM_KEY_L,AM_KEY_M,AM_KEY_N,
        AM_KEY_O,AM_KEY_P,AM_KEY_Q,AM_KEY_R,AM_KEY_S,AM_KEY_T,AM_KEY_U,
        AM_KEY_V,AM_KEY_W,AM_KEY_X,AM_KEY_Y,AM_KEY_Z
    };
    static const uint8_t digits[10]={AM_KEY_0,AM_KEY_1,AM_KEY_2,AM_KEY_3,
        AM_KEY_4,AM_KEY_5,AM_KEY_6,AM_KEY_7,AM_KEY_8,AM_KEY_9};
    if(byte>='a' && byte<='z') key=letters[byte-'a'];
    else if(byte>='A' && byte<='Z') key=letters[byte-'A'];
    else if(byte>='0' && byte<='9') key=digits[byte-'0'];
    else if(byte==27u) key=AM_KEY_ESCAPE;
    else if(byte=='\r' || byte=='\n') key=AM_KEY_RETURN;
    else if(byte==' ') key=AM_KEY_SPACE;
    return (AM_INPUT_KEYBRD_T){ .keydown=key!=AM_KEY_NONE,.keycode=key };
}
static uint64_t boot_time;
bool ioe_init(void)
{
    release_prefix=false; extended_prefix=false; pause_bytes=0;
    *(volatile uint32_t *)KEY_HEAD_ADDR=*(volatile uint32_t *)KEY_TAIL_ADDR;
    uart_discard_rx();
    boot_time=timer_uptime();
    /* 只发现后端，不清屏、不切换显示；bench/amtest 保留终端。 */
    am_gpu_probe();
    return true;
}
void ioe_read(int reg, void *buf)
{
    switch(reg) {
    case AM_UART_CONFIG: *(AM_UART_CONFIG_T *)buf=(AM_UART_CONFIG_T){ .present=true }; break;
    case AM_UART_RX: {
        uint8_t byte; ((AM_UART_RX_T *)buf)->data=uart_try_get(&byte)?(char)byte:(char)-1; break;
    }
    case AM_TIMER_CONFIG:
        *(AM_TIMER_CONFIG_T *)buf=(AM_TIMER_CONFIG_T){ .present=true,.has_rtc=false }; break;
    case AM_TIMER_UPTIME: ((AM_TIMER_UPTIME_T *)buf)->us=timer_uptime()-boot_time; break;
    case AM_INPUT_CONFIG: *(AM_INPUT_CONFIG_T *)buf=(AM_INPUT_CONFIG_T){ .present=true }; break;
    case AM_INPUT_KEYBRD: *(AM_INPUT_KEYBRD_T *)buf=keyboard_read(); break;
    case AM_GPU_CONFIG:
        am_gpu_config((AM_GPU_CONFIG_T *)buf); break;
    case AM_GPU_STATUS: *(AM_GPU_STATUS_T *)buf=(AM_GPU_STATUS_T){ .ready=am_gpu_ready() }; break;
    case AM_AUDIO_CONFIG: *(AM_AUDIO_CONFIG_T *)buf=(AM_AUDIO_CONFIG_T){0}; break;
    case AM_DISK_CONFIG: *(AM_DISK_CONFIG_T *)buf=(AM_DISK_CONFIG_T){0}; break;
    case AM_NET_CONFIG: *(AM_NET_CONFIG_T *)buf=(AM_NET_CONFIG_T){0}; break;
    default: halt(2);
    }
}
void ioe_write(int reg, void *buf)
{
    switch(reg) {
    case AM_UART_TX: uart_put_byte((uint8_t)((AM_UART_TX_T *)buf)->data); break;
    case AM_GPU_FBDRAW: am_gpu_draw((const AM_GPU_FBDRAW_T *)buf); break;
    default: halt(2);
    }
}
