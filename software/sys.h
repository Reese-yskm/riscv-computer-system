#ifndef SYS_H
#define SYS_H
#include <stdint.h>

/* Keep these addresses synchronized with soc_defs.vh. */
#define VGA_START          0x00200000u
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
#define TIMER_BASE         0x00500000u
#define TIMER_LOW_ADDR     (TIMER_BASE + 0x00u)

void vga_init(void);
void putch(char ch);
void putstr(const char *s);
void print_int(int n);
void print_uint32(uint32_t n);
char get_key(void);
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
