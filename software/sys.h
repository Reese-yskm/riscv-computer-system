#ifndef SYS_H
#define SYS_H
#include <stdint.h>

/* Keep these addresses synchronized with soc_defs.vh. */
#define VGA_START          0x00200000u
#define VGA_ATTR_START     0x00202000u /* 与字符同索引的 {背景,前景} */
#define VGA_ROW_STRIDE     128u
#define VGA_MAXLINE        30u
#define VGA_MAXCOL         70u
#define DISPLAY_BASE       0x00210000u
#define DISP_TOP_ROW       (DISPLAY_BASE + 0x00u)
#define DISP_CURSOR_ROW    (DISPLAY_BASE + 0x04u)
#define DISP_CURSOR_COL    (DISPLAY_BASE + 0x08u)
#define DISP_CURSOR_CTRL   (DISPLAY_BASE + 0x0Cu)
#define DISP_CURSOR_ENABLE (1u << 0)
#define DISP_CURSOR_BLINK  (1u << 1)

#define KEYBOARD_BASE      0x00300000u
#define KEY_HEAD_ADDR      (KEYBOARD_BASE + 0x00u)
#define KEY_TAIL_ADDR      (KEYBOARD_BASE + 0x04u)
#define KEY_BUFFER_BASE    (KEYBOARD_BASE + 0x100u)
#define KEY_FIFO_DEPTH     32u

#define GPIO_BASE          0x00400000u
#define AUDIO_BEEP_ADDR    (GPIO_BASE + 0x08u) /* 写 1 触发，读 bit0 忙 */
void audio_unknown_command(void);
enum { SFX_IMPACT=1, SFX_WIN, SFX_TYPE_HIT, SFX_TYPE_WRONG, SFX_TYPE_MISS, SFX_STOP=7 };
void audio_maze_impact(void);
void audio_game_effect(unsigned effect);
#define TIMER_BASE         0x00500000u
#define TIMER_LOW_ADDR     (TIMER_BASE + 0x00u)

/* UART 固定 115200、8O1；SW15=0 键盘输入，SW15=1 串口输入。 */
#define UART_BASE             0x00600000u
#define UART_TXDATA_ADDR      (UART_BASE + 0x00u)
#define UART_RXDATA_ADDR      (UART_BASE + 0x04u)
#define UART_STATUS_ADDR      (UART_BASE + 0x08u)
#define UART_ERRORS_ADDR      (UART_BASE + 0x0Cu)
#define UART_LEVELS_ADDR      (UART_BASE + 0x10u)
#define UART_BAUD_ADDR        (UART_BASE + 0x14u)
#define UART_STATUS_RX_VALID  (1u << 0)
#define UART_STATUS_TX_READY  (1u << 1)
#define UART_STATUS_TX_IDLE   (1u << 2)
#define UART_ERROR_PARITY     (1u << 0)
#define UART_ERROR_FRAME      (1u << 1)
#define UART_ERROR_OVERFLOW   (1u << 2)
#define UART_ERROR_ZERO_KEY   (1u << 3)
#define UART_ERROR_MASK       15u
#define UART_CRYPT_STATE_ADDR (UART_BASE + 0x20u)
#define UART_CRYPT_DATA_ADDR  (UART_BASE + 0x24u)
#define UART_CRYPT_KEY_ADDR   (UART_BASE + 0x28u)
#define UART_CRYPT_COUNT_ADDR (UART_BASE + 0x2Cu)
void uart_crypto_demo(void);

void uart_init(void);
int uart_try_get(uint8_t *value);
void uart_put_byte(uint8_t value);
void uart_discard_rx(void);
uint32_t uart_get_errors(void);
uint32_t uart_get_levels(void);
void uart_clear_errors(uint32_t mask);
void uart_console_putch(char ch);
int console_uart_selected(void);

/* 颜色编号与 VGA 调色板、ANSI 基本色一致。 */
#define CONSOLE_RED    1u
#define CONSOLE_GREEN  2u
#define CONSOLE_YELLOW 3u
#define CONSOLE_CYAN   6u
#define CONSOLE_WHITE  7u
void console_set_color(uint8_t color);
void shell_execute(const char *line);
void shell_prompt(void);
void vga_init(void);
void console_clear(void);
void console_app_save(void);
void console_app_save_and_hide(void);
void console_app_restore(void);
void putch(char ch);
void vga_putch(char ch); /* 只显示，不镜像到串口，供原始密文输出使用。 */
void putstr(const char *s);
void print_int(int n);
void print_uint32(uint32_t n);
/* 普通字符沿用 ASCII，扩展按键使用独立事件值，不混入命令文本。 */
enum { KEY_LEFT=256, KEY_RIGHT, KEY_UP, KEY_DOWN, KEY_DELETE, KEY_CLEAR };
#define EDIT_LINE_SIZE 128u
#define EDIT_HISTORY_SIZE 8u
int get_key_event(void);
void keyboard_reset_state(void);
void keyboard_consume_enter(void);
char get_key(void);
void maze_run(void);
void mario_run(unsigned interval);
int mario_run_desktop(void);
/* Call after committing the desktop frame to retire the NES display. */
int mario_desktop_finish(void);
void show_about(void);
void boot_show(void);
void desktop_show(void);
int desktop_take_new_terminal(void);
void boot_button_poll(void);
void console_swatch(unsigned color);
int serial_key_event(uint8_t byte, uint32_t now);
int serial_key_poll(uint32_t now);
void serial_keys_reset(void);
void line_editor_begin(void);
void line_editor_reset_history(void);
int line_editor_feed(int event);
const char *line_editor_text(void);
unsigned int line_editor_cursor(void);
void console_edit_begin(void);
void console_edit_render(const char *text, unsigned int len, unsigned int pos);
void console_edit_finish(const char *text, unsigned int len);
unsigned int shell_matches(const char *prefix, unsigned int len,
                           const char **matches, unsigned int capacity);
int my_strcmp(const char *a, const char *b);
int my_strncmp(const char *a, const char *b, int n);
int my_atoi(const char *s);
int calc_fib(int n);

unsigned int __mulsi3(unsigned int a, unsigned int b);
unsigned int __udivsi3(unsigned int a, unsigned int b);
unsigned int __umodsi3(unsigned int a, unsigned int b);
int __divsi3(int a, int b);
int __modsi3(int a, int b);
#endif
