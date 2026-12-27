/* 软件模块 | stdlib.c | 提供基础运行库函数 */
#include <klib.h>
#include "nexysa7.h"

/* ============================================================
 * 简单 AM 运行库：线性堆在每次应用入口重新使用。
 * free 不逐块回收，不用于长期任意分配的操作系统场景。
 * ============================================================ */
static uintptr_t next_free;
static unsigned int random_state=1;
void am_heap_reset(void) { next_free=(uintptr_t)heap.start; random_state=1; }
void *malloc(size_t n)
{
    uintptr_t aligned=(next_free+7u)&~(uintptr_t)7u;
    if(!n || aligned>(uintptr_t)heap.end || n>(uintptr_t)heap.end-aligned) return NULL;
    next_free=aligned+n; return (void *)aligned;
}
void free(void *p) { (void)p; }
void srand(unsigned int seed) { random_state=seed; }
int rand(void) { random_state=random_state*1103515245u+12345u; return (int)((random_state>>1)&0x7fffffffu); }
int abs(int value) { return value<0?-value:value; }
int atoi(const char *text)
{
    int sign=1,result=0;
    while(*text==' ' || *text=='\t') ++text;
    if(*text=='-' || *text=='+') { if(*text=='-') sign=-1; ++text; }
    while(*text>='0' && *text<='9') { result=result*10+(*text-'0'); ++text; }
    return result*sign;
}
