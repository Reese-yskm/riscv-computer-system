#include "sys.h"

/* ============================================================
 * 未知命令提示音：写一次即返回，80 ms 时长由硬件完成。
 * 不对参数错误、空输入、补全失败或正常命令发声。
 * ============================================================ */
void audio_unknown_command(void)
{
    *(volatile uint32_t *)AUDIO_BEEP_ADDR=1u;
}

/* Reuse the asynchronous board tone and leave any in-flight tone alone. */
void audio_maze_impact(void)
{
    volatile uint32_t *const beep = (volatile uint32_t *)AUDIO_BEEP_ADDR;
    if (!(*beep & 1u)) *beep = 1u;
}
