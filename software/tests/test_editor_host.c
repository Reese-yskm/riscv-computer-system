/* Host-only tests of actual editor/input/key/shell/display software.
 * No RTL simulation or physical serial/audio hardware is used. */
#define main baseline_console_main
#include "test_console_host.c"
#undef main

static void typed(const char *text)
{
    while(*text) check(!line_editor_feed((unsigned char)*text++));
}
static void expect_edit(const char *expected,unsigned int pos)
{
    unsigned int i,anchor;
    volatile unsigned char *v=(volatile unsigned char *)VGA_START;
    volatile unsigned char *a=(volatile unsigned char *)VGA_ATTR_START;
    check(!strcmp(line_editor_text(),expected));
    check(line_editor_cursor()==pos);
    anchor=*(volatile uint32_t *)DISP_CURSOR_ROW-(7u+pos)/70u;
    check(*(volatile uint32_t *)DISP_CURSOR_COL==(7u+pos)%70u);
    for(i=0;expected[i];i++) {
        unsigned int at=(anchor+(7u+i)/70u)*128u+(7u+i)%70u;
        check(v[at]==(unsigned char)expected[i] && a[at]==CONSOLE_WHITE);
    }
    check(!memcmp((const void *)(v+anchor*128u),"MyOS > ",7));
    for(i=0;i<7;i++) check(a[anchor*128u+i]==CONSOLE_GREEN);
}
static int scan(unsigned int code)
{
    volatile uint32_t *head=(volatile uint32_t *)KEY_HEAD_ADDR;
    volatile uint32_t *tail=(volatile uint32_t *)KEY_TAIL_ADDR;
    *(volatile uint32_t *)(uintptr_t)(KEY_BUFFER_BASE+*tail*4u)=code;
    *tail=(*tail+1u)&31u;
    check(*head!=*tail);
    return get_key_event();
}

/* Interpret emitted ANSI cursor/erase commands in a 70x30 terminal.
 * Compare serial-visible contents and caret with VGA after wrapped edits. */
static void serial_matches_vga(void)
{
    char screen[30][70];
    unsigned int r=0,c=0,i=0,n,j;
    memset(screen,' ',sizeof(screen));
    while(i<captured_count) {
        unsigned char ch=(unsigned char)captured[i++];
        if(ch==27 && i<captured_count && captured[i]=='[') {
            ++i; n=0;
            while(i<captured_count && (unsigned char)captured[i]<0x40u) {
                ch=(unsigned char)captured[i++];
                if(ch>='0' && ch<='9') n=n*10u+(unsigned int)(ch-'0');
            }
            assert(i<captured_count); ch=(unsigned char)captured[i++];
            if(ch=='A') r=n>r?0:r-n;
            else if(ch=='C') c+=n;
            else if(ch=='K') { check(n==2); memset(screen[r],' ',70); }
        } else if(ch=='\r') c=0;
        else if(ch=='\n') {
            c=0;
            if(++r==30) { memmove(screen[0],screen[1],29u*70u); memset(screen[29],' ',70); r=29; }
        } else if(ch>=32 && ch<=126) {
            /* Delayed auto-wrap, cancelled by the next CR on a full row. */
            if(c==70) { c=0; ++r; }
            check(r<30 && c<70); screen[r][c++]=(char)ch;
        }
    }
    check(r==*(volatile uint32_t *)DISP_CURSOR_ROW);
    check(c==*(volatile uint32_t *)DISP_CURSOR_COL);
    for(r=0;r<30;r++) for(j=0;j<70;j++)
        check(screen[r][j]==*(volatile char *)(uintptr_t)(VGA_START+r*128u+j));
}

int main(void)
{
    unsigned int i;
    char longline[128];
    (void)map_mmio(VGA_START,0x11000); (void)map_mmio(KEYBOARD_BASE,4096);
    (void)map_mmio(TIMER_BASE,4096);
    vga_init(); line_editor_begin();
    typed("echo unfinished");
    check(serial_key_event(12,0)==KEY_CLEAR);
    check(!line_editor_feed(KEY_CLEAR));
    expect_edit("echo unfinished",15);
    check(strstr(captured,"\033[2J\033[H")!=NULL);
    line_editor_begin();
    typed("echo ac"); line_editor_feed(KEY_LEFT); typed("b");
    expect_edit("echo abc",7);
    line_editor_feed(KEY_DELETE); expect_edit("echo ab",7);
    line_editor_feed('\b'); expect_edit("echo a",6);
    check(line_editor_feed('\n')); line_editor_begin();
    typed("draft"); line_editor_feed(KEY_LEFT);
    line_editor_feed(KEY_UP); expect_edit("echo a",6);
    line_editor_feed(KEY_DOWN); expect_edit("draft",4);
    line_editor_feed(KEY_LEFT); line_editor_feed(KEY_LEFT);
    line_editor_feed(KEY_LEFT); line_editor_feed(KEY_LEFT); line_editor_feed(KEY_LEFT);
    expect_edit("draft",0); line_editor_feed('\b'); expect_edit("draft",0);
    line_editor_begin(); typed("ec"); line_editor_feed('\t'); expect_edit("echo ",5);
    typed("123"); check(line_editor_feed('\n')); line_editor_begin();
    typed("echo 9"); line_editor_feed(KEY_LEFT); line_editor_feed(KEY_LEFT);
    line_editor_feed('\t'); expect_edit("echo 9",4); /* Existing argument retained. */
    line_editor_begin(); line_editor_feed('\t'); expect_edit("",0);
    check(strstr(captured,"crypt")!=NULL);
    for(i=0;i<12;i++) {
        line_editor_begin(); typed("echo "); line_editor_feed((int)('A'+i));
        check(line_editor_feed('\n'));
    }
    line_editor_begin();
    for(i=0;i<20;i++) line_editor_feed(KEY_UP);
    expect_edit("echo E",6); /* Only last eight history entries remain. */
    for(i=0;i<20;i++) line_editor_feed(KEY_DOWN);
    expect_edit("",0);

    /* Bottom-of-screen wrap, insertion, shrink and serial/VGA alignment. */
    captured_count=0; vga_init();
    for(i=0;i<29;i++) putch('\n');
    line_editor_begin();
    for(i=0;i<127;i++) longline[i]=(char)('a'+i%26u);
    longline[127]=0; typed(longline); expect_edit(longline,127);
    line_editor_feed('X'); expect_edit(longline,127); /* Capacity: no overrun. */
    for(i=0;i<80;i++) line_editor_feed(KEY_LEFT);
    expect_edit(longline,47); serial_matches_vga();
    for(i=0;i<80;i++) line_editor_feed(KEY_DELETE);
    longline[47]=0; expect_edit(longline,47); serial_matches_vga();

    serial_keys_reset();
    check(serial_key_event(27,0)==0); check(serial_key_event('[',1)==0);
    check(serial_key_event('D',2)==KEY_LEFT);
    check(!serial_key_event(27,3)); check(!serial_key_event('[',4));
    check(!serial_key_event('3',5)); check(serial_key_event('~',6)==KEY_DELETE);
    check(!serial_key_event(27,7)); check(!serial_key_event('O',8));
    check(serial_key_event('A',9)==KEY_UP);
    check(serial_key_event('\r',10)=='\n'); check(!serial_key_event('\n',11));
    check(serial_key_event(127,12)=='\b'); check(serial_key_event(12,13)==KEY_CLEAR);
    check(!serial_key_event(27,14)); check(!serial_key_event('[',15));
    check(!serial_key_event('H',16)); /* Home not implemented. */
    check(!serial_key_event(27,20)); check(serial_key_event('e',200000)=='e');
    check(!serial_key_event(27,300000)); check(!serial_key_poll(350000));
    check(serial_key_poll(400001)==27); check(!serial_key_poll(500000));
    check(!serial_key_event(27,500001)); check(!serial_key_event('[',500002));
    check(!serial_key_poll(700000));
    check(!serial_key_event(27,700001)); check(!serial_key_event('[',700002));
    check(serial_key_event('C',700003)==KEY_RIGHT); check(!serial_key_poll(900000));
    check(!scan(0xe0)); check(scan(0x6b)==KEY_LEFT);
    check(!scan(0xe0)); check(!scan(0xf0)); check(!scan(0x6b));
    check(!scan(0xe0)); check(scan(0x71)==KEY_DELETE);
    check(scan(0x0d)=='\t'); check(scan(0x1c)=='a');
    check(!scan(0x14)); check(scan(0x4b)==KEY_CLEAR);
    check(!scan(0xf0)); check(!scan(0x14)); check(scan(0x4b)=='l');
    check(!scan(0xe0)); check(!scan(0x14)); check(scan(0x4b)==KEY_CLEAR);
    keyboard_reset_state(); check(scan(0x4b)=='l');
    /* A new desktop terminal discards the previous line, screen and history. */
    typed("echo previous"); check(line_editor_feed('\n')); line_editor_begin();
    typed("old draft");
    console_clear(); line_editor_reset_history(); line_editor_begin();
    line_editor_feed(KEY_UP); expect_edit("",0);
    check(*(volatile char *)(uintptr_t)(VGA_START+128u)==' ');
    typed("hello"); check(line_editor_feed('\n')); line_editor_begin();
    line_editor_feed(KEY_UP); expect_edit("hello",5);

    check(scan(0x5a)=='\n'); keyboard_consume_enter();
    check(!scan(0x5a)); check(!scan(0xf0)); check(!scan(0x5a));
    check(scan(0x5a)=='\n'); check(!scan(0xf0)); check(!scan(0x5a));
    check(!scan(0xe0)); check(scan(0x5a)=='\n'); keyboard_consume_enter();
    check(!scan(0xe0)); check(!scan(0x5a));
    check(!scan(0xe0)); check(!scan(0xf0)); check(!scan(0x5a));
    check(!scan(0xe0)); check(scan(0x5a)=='\n');
    printf("Editor/input host tests: %u checks, PASS\n",checks);
    return 0;
}
