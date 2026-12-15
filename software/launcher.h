#ifndef LAUNCHER_H
#define LAUNCHER_H

enum { LAUNCH_TERMINAL, LAUNCH_MAZE, LAUNCH_TYPING, LAUNCH_ABOUT, LAUNCH_COUNT };
void launcher_draw(unsigned slot,unsigned selected,int previous);

#endif
