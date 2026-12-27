/* 软件模块 | launcher.h | 绘制桌面菜单并处理选择 */
#ifndef LAUNCHER_H
#define LAUNCHER_H

enum { LAUNCH_TERMINAL, LAUNCH_MAZE, LAUNCH_TYPING, LAUNCH_MARIO, LAUNCH_ABOUT, LAUNCH_COUNT };
void launcher_notice(const char *message);
void launcher_draw(unsigned slot,unsigned selected,int previous);

#endif
