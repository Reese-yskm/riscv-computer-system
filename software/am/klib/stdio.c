/* 软件模块 | stdio.c | 提供格式化输出 */
#include <klib.h>
#include <stdarg.h>

/* ============================================================
 * AM 应用格式化输出：支持整数、字符、字符串、宽度及零填充。
 * printf 复用 TRM putch；snprintf 返回未截断长度并保证尾零。
 * 未实现浮点格式、动态宽度或 locale，不冒充完整标准库。
 * ============================================================ */
typedef struct { char *buffer; size_t size,count; int console; } sink;
static void emit(sink *out,char ch)
{
    if(out->console) putch(ch);
    else if(out->size && out->count<out->size-1u) out->buffer[out->count]=ch;
    ++out->count;
}
static int format(sink *out,const char *text,va_list args)
{
    while(*text) {
        if(*text!='%') { emit(out,*text++); continue; }
        ++text;
        int left=0,zero=0,width=0,longs=0;
        if(*text=='-') { left=1; ++text; }
        if(*text=='0') { zero=1; ++text; }
        while(*text>='0' && *text<='9') { if(width<1024) width=width*10+(*text-'0'); ++text; }
        while(*text=='l') { ++longs; ++text; }
        char spec=*text;
        if(!spec) break;
        ++text;
        if(spec=='%') { emit(out,'%'); continue; }
        if(spec=='s' || spec=='c') {
            char one; const char *s;
            if(spec=='s') { s=va_arg(args,const char *); if(!s) s="(null)"; }
            else { one=(char)va_arg(args,int); s=&one; }
            size_t n=spec=='c'?1u:strlen(s);
            int padding=width>(int)n?width-(int)n:0;
            if(!left) while(padding-->0) emit(out,' ');
            for(size_t i=0;i<n;++i) emit(out,s[i]);
            if(left) while(padding-->0) emit(out,' ');
            continue;
        }
        if(spec=='d' || spec=='i' || spec=='u' || spec=='x' || spec=='X' || spec=='p') {
            uint64_t value; int negative=0;
            unsigned int base=(spec=='x' || spec=='X' || spec=='p')?16u:10u;
            if(spec=='p') value=(uintptr_t)va_arg(args,void *);
            else if(spec=='d' || spec=='i') {
                int64_t v=longs>1?va_arg(args,long long):(longs?va_arg(args,long):va_arg(args,int));
                negative=v<0; value=negative?0u-(uint64_t)v:(uint64_t)v;
            } else value=longs>1?va_arg(args,unsigned long long):(longs?va_arg(args,unsigned long):va_arg(args,unsigned int));
            char digits[32]; unsigned int n=0;
            const char *alphabet=spec=='X'?"0123456789ABCDEF":"0123456789abcdef";
            do { digits[n++]=alphabet[value%base]; value/=base; } while(value);
            int padding=width>(int)n+negative?width-(int)n-negative:0;
            if(!left && !zero) while(padding-->0) emit(out,' ');
            if(negative) emit(out,'-');
            if(!left && zero) while(padding-->0) emit(out,'0');
            while(n) emit(out,digits[--n]);
            if(left) while(padding-->0) emit(out,' ');
        } else { emit(out,'%'); emit(out,spec); }
    }
    if(!out->console && out->size) out->buffer[out->count<out->size?out->count:out->size-1u]=0;
    return (int)out->count;
}
int vsnprintf(char *out,size_t n,const char *fmt,va_list ap)
{
    sink s={ .buffer=out,.size=n,.count=0,.console=0 }; return format(&s,fmt,ap);
}
int vsprintf(char *out,const char *fmt,va_list ap) { return vsnprintf(out,(size_t)-1,fmt,ap); }
int snprintf(char *out,size_t n,const char *fmt,...)
{
    va_list ap; va_start(ap,fmt); int r=vsnprintf(out,n,fmt,ap); va_end(ap); return r;
}
int sprintf(char *out,const char *fmt,...)
{
    va_list ap; va_start(ap,fmt); int r=vsprintf(out,fmt,ap); va_end(ap); return r;
}
int printf(const char *fmt,...)
{
    va_list ap; va_start(ap,fmt); sink s={ .buffer=NULL,.size=0,.count=0,.console=1 };
    int r=format(&s,fmt,ap); va_end(ap); return r;
}
