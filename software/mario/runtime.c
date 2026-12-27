/* 软件模块 | runtime.c | 连接模拟器与固件服务 */
#include "api.h"
#include "fce.h"
#include "psg.h"
#include <klib.h>
const mario_api *mario_host;
int mario_exit;
unsigned mario_frames,mario_draws;
void putch(char c) { mario_host->character(c); }
void halt(int code) { (void)code; __builtin_trap();for(;;){} }
int mario_main(const mario_api *api)
{
    if(!api || api->version!=MARIO_ABI) return -1;
    mario_host=api;
    extern unsigned char rom_mario_nes[];
    extern unsigned int rom_mario_nes_len;
    if(rom_mario_nes_len!=40976u || fce_load_rom((char *)rom_mario_nes)) return -2;
    fce_init();psg_init();
    fce_run();
    return mario_exit<0?mario_exit:0;
}
