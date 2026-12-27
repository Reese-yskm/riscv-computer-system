/* 软件模块 | editor.c | 维护命令行编辑状态 */
#include "sys.h"

/* ============================================================
 * 命令行编辑：127 字符、8 条历史，左右移动与中间插入/删除。
 * 上键保存当前草稿，下键回到底部恢复草稿及原光标位置。
 * Tab 只补全命令名；多项匹配先扩展公共前缀，否则显示候选。
 * 历史仅保存在当前终端会话中。
 * ============================================================ */
static char line[EDIT_LINE_SIZE], draft[EDIT_LINE_SIZE];
static char history[EDIT_HISTORY_SIZE][EDIT_LINE_SIZE];
static unsigned int length, position, used, draft_pos;
static int selected=-1;
static unsigned int copy(char *dest, const char *src)
{
    unsigned int n=0;
    while(src[n]) { dest[n]=src[n]; ++n; }
    dest[n]=0; return n;
}
const char *line_editor_text(void) { return line; }
unsigned int line_editor_cursor(void) { return position; }
void line_editor_reset_history(void)
{
    used=draft_pos=0; draft[0]=0; selected=-1;
}
void line_editor_begin(void)
{
    length=position=0; line[0]=0; selected=-1;
    console_edit_begin(); console_edit_render(line,length,position);
}
static void insert(char c)
{
    unsigned int i;
    if(length>=EDIT_LINE_SIZE-1u) return;
    for(i=length+1u;i>position;--i) line[i]=line[i-1u];
    line[position++]=c; ++length;
}
static void erase(void)
{
    unsigned int i;
    if(position>=length) return;
    for(i=position;i<length;++i) line[i]=line[i+1u];
    --length;
}
static void remember(void)
{
    unsigned int i;
    const char *text=line;
    while(*text==' ') ++text;
    if(!*text || (used && !my_strcmp(history[used-1u],line))) return;
    if(used==EDIT_HISTORY_SIZE) {
        for(i=1;i<used;++i) copy(history[i-1u],history[i]);
        --used;
    }
    copy(history[used++],line);
}
static void complete(void)
{
    const char *matches[16];
    unsigned int start=0,end,n,common,i,j;
    while(line[start]==' ') ++start;
    end=start; while(line[end] && line[end]!=' ') ++end;
    if(position!=end) return;
    n=shell_matches(line+start,end-start,matches,16u);
    if(!n || n>16u) return;
    common=end-start;
    while(matches[0][common]) {
        for(i=1;i<n;++i) if(matches[i][common]!=matches[0][common]) break;
        if(i<n) break;
        ++common;
    }
    if(common>end-start) {
        for(j=end-start;j<common;++j) insert(matches[0][j]);
    } else if(n>1u) {
        console_edit_finish(line,length);
        console_set_color(CONSOLE_CYAN);
        for(i=0;i<n;++i) { putstr(matches[i]); putstr(i+1u<n?"  ":"\n"); }
        console_set_color(CONSOLE_WHITE); console_edit_begin();
    }
    if(n==1u && position==length) insert(' ');
}
int line_editor_feed(int event)
{
    if(!event) return 0;
    if(event==KEY_CLEAR) {
        console_clear();
        console_edit_begin();
        console_edit_render(line,length,position);
        return 0;
    }
    if(event=='\n' || event=='\r') {
        console_edit_finish(line,length); remember(); return 1;
    }
    if(event==KEY_UP) {
        if(used) {
            if(selected<0) { copy(draft,line); draft_pos=position; selected=(int)used; }
            if(selected>0) --selected;
            length=copy(line,history[(unsigned int)selected]); position=length;
        }
    } else if(event==KEY_DOWN) {
        if(selected>=0) {
            ++selected;
            if((unsigned int)selected>=used) {
                length=copy(line,draft); position=draft_pos; selected=-1;
            } else { length=copy(line,history[(unsigned int)selected]); position=length; }
        }
    } else if(event==KEY_LEFT) { if(position) --position; }
    else if(event==KEY_RIGHT) { if(position<length) ++position; }
    else {
        if(event=='\t') complete();
        else if(event=='\b') { if(position) { --position; erase(); } }
        else if(event==KEY_DELETE) erase();
        else if(event>=32 && event<=126) insert((char)event);
        selected=-1;
    }
    console_edit_render(line,length,position); return 0;
}
