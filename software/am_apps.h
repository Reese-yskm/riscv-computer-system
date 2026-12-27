/* 软件模块 | am_apps.h | 声明 AM 应用入口 */
#ifndef MYOS_AM_APPS_H
#define MYOS_AM_APPS_H
/* 终端仅依赖应用入口，不引入 AM 宏或底层寄存器。 */
void am_launch_typing(void);
int am_launch_typing_desktop(void);
void am_launch_benchmark(unsigned int runs);
void am_show_info(void);
#endif
