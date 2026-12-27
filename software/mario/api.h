/* 软件模块 | api.h | 声明应用与固件之间的调用接口 */
#ifndef MYOS_MARIO_API_H
#define MYOS_MARIO_API_H
#include <am.h>
#define MARIO_ABI 0x4d415202u
#define MARIO_IMAGE 0x86000000u
#define MARIO_LIMIT 0x86800000u
#define MARIO_HEADER 0x87f02000u
/* 同步调用共享地址空间，应用使用独立的 DDR 栈。
 * 函数指针由当前固件传入，避免固化地址。 */
typedef struct {
    uint32_t version;
    uint32_t (*time_us)(void);
    AM_INPUT_KEYBRD_T (*key)(void);
    int (*present)(const uint8_t *,const uint8_t *,const uint16_t *);
    void (*character)(char);
    uint32_t pulse_input;
    uint32_t frame_limit; /* Zero on board; finite in the native smoke test. */
    uint32_t present_interval; /* 1, 2 or 4 emulated frames. */
} mario_api;
#endif
