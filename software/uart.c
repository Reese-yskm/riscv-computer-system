/* 软件模块 | uart.c | 处理串口输入输出 */
#include "sys.h"

/* ============================================================
 * UART 轮询驱动，固定 115200、8O1。
 * 寄存器使用对齐的 volatile 32 位访问，与 uart_device.v 一致。
 * 包含教学用 LFSR 加扰演示；独立加载器不依赖此软件运行。
 * 不提供中断、DMA 或 CPU 现场调试。
 * ============================================================ */

static volatile uint32_t * const uart_txdata =
    (volatile uint32_t *)UART_TXDATA_ADDR;
static volatile const uint32_t * const uart_rxdata =
    (volatile const uint32_t *)UART_RXDATA_ADDR;
static volatile const uint32_t * const uart_status =
    (volatile const uint32_t *)UART_STATUS_ADDR;
static volatile uint32_t * const uart_errors =
    (volatile uint32_t *)UART_ERRORS_ADDR;
static volatile const uint32_t * const uart_levels =
    (volatile const uint32_t *)UART_LEVELS_ADDR;

int uart_try_get(uint8_t *value)
{
    if ((*uart_status & UART_STATUS_RX_VALID) == 0u) return 0;
    *value = (uint8_t)*uart_rxdata; /* 读请求在硬件中只弹出一次。 */
    return 1;
}

void uart_put_byte(uint8_t value)
{
    while ((*uart_status & UART_STATUS_TX_READY) == 0u) { }
    *uart_txdata = (uint32_t)value;
}

void uart_discard_rx(void)
{
    uint8_t ignored;
    /* 最多清除当前容量，持续输入也不能令初始化永远等待。 */
    unsigned int i;
    for (i = 0; i < 64u && uart_try_get(&ignored); ++i) { }
}

void uart_init(void)
{
    uart_discard_rx();
    *uart_errors = UART_ERROR_MASK;
}

uint32_t uart_get_errors(void) { return *uart_errors; }
uint32_t uart_get_levels(void) { return *uart_levels; }
void uart_clear_errors(uint32_t mask) { *uart_errors = mask & UART_ERROR_MASK; }

/* 输出镜像到串口：换行使用 CRLF，退格删除使用 BS/空格/BS。
 * 电脑串口终端应关闭本地回显，避免一份输入显示两次。 */
void uart_console_putch(char ch)
{
    if (ch == '\n') {
        uart_put_byte((uint8_t)'\r');
        uart_put_byte((uint8_t)'\n');
    } else if (ch == '\b') {
        uart_put_byte((uint8_t)'\b');
        uart_put_byte((uint8_t)' ');
        uart_put_byte((uint8_t)'\b');
    } else {
        uart_put_byte((uint8_t)ch);
    }
}

int console_uart_selected(void)
{
    volatile const uint32_t *switches = (volatile const uint32_t *)GPIO_BASE;
    return (*switches & (1u << 15)) != 0u;
}

/* ============================================================
 * crypt：原始串口字符加扰演示。
 * 进入时从 SW[7:0] 重载非零密钥，BTNU 可再次重载。
 * 每字符由硬件取六位 LFSR 序列，原始密文直接发串口。
 * 支持 '?' 和 '@'～'~'，CR/LF 仅分隔显示，不消耗序列。
 * Ctrl+]（0x1D）退出；不把密文送入普通命令解释器。
 * 这是可逆教学加扰，不适合保护真实机密数据。
 * ============================================================ */
void uart_crypto_demo(void)
{
    volatile uint32_t *state=(volatile uint32_t *)UART_CRYPT_STATE_ADDR;
    volatile uint32_t *data=(volatile uint32_t *)UART_CRYPT_DATA_ADDR;
    volatile const uint32_t *key=(volatile const uint32_t *)UART_CRYPT_KEY_ADDR;
    uint8_t value;

    if (!console_uart_selected()) {
        putstr("Select UART input with SW15=1 first.\n");
        return;
    }
    if ((*key & 0xffu)==0u) {
        putstr("Set a nonzero key on SW[7:0].\n");
        return;
    }
    *state=1u;
    putstr("LFSR demo: '?' or '@'..'~'; Ctrl+] exits.\n");
    putstr("BTNU reloads SW[7:0]; reset the same key to decrypt.\n");
    putstr("CR/LF do not advance the sequence.\n");

    for (;;) {
        uint32_t errors=uart_get_errors();
        (void)get_key(); /* 排空未选中的键盘来源。 */
        if (errors!=0u) {
            uart_clear_errors(errors);
            uart_discard_rx();
            putstr("\nCrypto input error; restart with the same key.\n");
            break;
        }
        if (!console_uart_selected()) break;
        if (!uart_try_get(&value)) continue;
        if (value==0x1du) break;
        if (value=='\r' || value=='\n') {
            uart_put_byte(value);
            if (value=='\n') vga_putch('\n');
            continue;
        }
        if (!(value==0x3fu || (value>=0x40u && value<=0x7eu))) {
            putstr("\nUnsupported character; restart crypto session.\n");
            break;
        }
        *data=(uint32_t)value;
        value=(uint8_t)*data;
        uart_put_byte(value);
        vga_putch((char)value);
    }
    putstr("\nCrypto demo ended.\n");
}
