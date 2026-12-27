/* 软件模块 | string.c | 提供字符串和内存操作 */
#include <klib.h>

/* AM 应用使用的字符串与内存函数；不依赖宿主 libc。 */
void *memset(void *s,int c,size_t n) { unsigned char *p=s; while(n--) *p++=(unsigned char)c; return s; }
void *memcpy(void *d,const void *s,size_t n) { unsigned char *p=d; const unsigned char *q=s; while(n--) *p++=*q++; return d; }
void *memmove(void *d,const void *s,size_t n)
{
    unsigned char *p=d; const unsigned char *q=s;
    if((uintptr_t)p<(uintptr_t)q) { for(size_t i=0;i<n;++i) p[i]=q[i]; }
    else { while(n) { --n; p[n]=q[n]; } }
    return d;
}
int memcmp(const void *a,const void *b,size_t n)
{
    const unsigned char *p=a,*q=b;
    while(n--) { if(*p!=*q) return (int)*p-(int)*q; ++p; ++q; } return 0;
}
size_t strlen(const char *s) { const char *p=s; while(*p) ++p; return (size_t)(p-s); }
char *strcpy(char *d,const char *s) { char *p=d; while((*p++=*s++)!=0) { } return d; }
char *strcat(char *d,const char *s) { strcpy(d+strlen(d),s); return d; }
char *strncpy(char *d,const char *s,size_t n)
{
    size_t i=0; for(;i<n && s[i];++i) d[i]=s[i]; for(;i<n;++i) d[i]=0; return d;
}
int strcmp(const char *a,const char *b)
{
    while(*a && *a==*b) { ++a; ++b; } return (int)(unsigned char)*a-(int)(unsigned char)*b;
}
int strncmp(const char *a,const char *b,size_t n)
{
    while(n && *a && *a==*b) { --n; ++a; ++b; }
    return n ? (int)(unsigned char)*a-(int)(unsigned char)*b : 0;
}
