/* ============================================================
 * 基于 BryanHeBY/NJU_DigitalDesignProject 的终端 type 游戏。
 * 来源提交见 ../../upstream/PROVENANCE.md，原文保存在 upstream。
 * 保留下落、命中反弹、漏字/误击统计及三档速度。
 * 本板适配：可反复调用、动态分辨率、DDR 多帧、像素 HUD 和终端返回。
 * ============================================================ */
#include "sys.h"
#include <am.h>
#include <klib.h>
#include <klib-macros.h>
#include <am-graphics.h>

#define FPS 30
#define CPS 5
#define CHAR_W 8
#define CHAR_H 16
#define NCHAR 128
#define COL_WHITE 0xeeeeee
#define COL_RED 0xff0033
#define COL_GREEN 0x00cc33
#define COL_PURPLE 0x2a0a29

int speed = 1;
int typing_previous_count;
static int pre_len = 0;
static bool spawn_on_right;

enum
{
  WHITE = 0,
  RED,
  GREEN,
  PURPLE
};
struct character
{
  char ch;
  int x, y, v, t;
} chars[NCHAR];

int screen_w, screen_h, hit, miss, wrong;
uint32_t texture[3][26][CHAR_W * CHAR_H], blank[CHAR_W * CHAR_H];

int min(int a, int b)
{
  return (a < b) ? a : b;
}

int randint(int l, int r)
{
  return l + (rand() & 0x7fffffff) % (r - l + 1);
}

void new_char()
{
  for (int i = 0; i < (int)LENGTH(chars); i++)
  {
    struct character *c = &chars[i];
    if (!c->ch)
    {
      c->ch = (char)('A' + randint(0, 25));
      /* Alternate screen halves while keeping the position random within each half. */
      int last_x = screen_w - CHAR_W;
      int midpoint = (last_x + 1) / 2;
      c->x = spawn_on_right ? randint(midpoint, last_x) : randint(0, midpoint - 1);
      spawn_on_right = !spawn_on_right;
      c->y = 32; // 上方预留像素统计栏。
      c->v = (screen_h - CHAR_H + 1) / randint(FPS * 3 / 2, FPS * 2) / speed;
      c->t = 0;
      return;
    }
  }
}

void game_logic_update(int frame)
{
  if (frame % (FPS / CPS * speed) == 0)
    new_char();
  for (int i = 0; i < (int)LENGTH(chars); i++)
  {
    struct character *c = &chars[i];
    if (c->ch)
    {
      if (c->t > 0)
      {
        if (--c->t == 0)
        {
          c->ch = '\0';
        }
      }
      else
      {
        c->y += c->v;
        if (c->y < 0)
        {
          c->ch = '\0';
        }
        if (c->y + CHAR_H >= screen_h)
        {
          miss++;
          audio_game_effect(SFX_TYPE_MISS);
          c->v = 0;
          c->y = screen_h - CHAR_H;
          c->t = FPS;
        }
      }
    }
  }
}

/* 反弹的字母在游戏区域裁剪，不覆盖上方统计栏。 */
static void draw_character(int x,int y,uint32_t *pixels)
{
  int rows=CHAR_H;
  if(y<32) {
    int skip=32-y;
    if(skip>=rows) return;
    pixels+=skip*CHAR_W; rows-=skip; y=32;
  }
  io_write(AM_GPU_FBDRAW,x,y,pixels,CHAR_W,rows,false);
}
void render(bool console_stats)
{
  static int x[NCHAR], y[NCHAR];
  int n = 0;
  /* 旧位置逐帧保存在独立变量中，每次新游戏重置。 */
  extern int typing_previous_count;
  n=typing_previous_count;

  for (int i = 0; i < n; i++)
  {
    draw_character(x[i],y[i],blank);
  }

  n = 0;
  for (int i = 0; i < (int)LENGTH(chars); i++)
  {
    struct character *c = &chars[i];
    if (c->ch)
    {
      x[n] = c->x;
      y[n] = c->y;
      n++;
      int col = (c->v > 0) ? WHITE : (c->v < 0 ? GREEN : RED);
      draw_character(c->x,c->y,texture[col][c->ch - 'A']);
    }
  }
  typing_previous_count=n;
  static int old_hit=-1,old_miss=-1,old_wrong=-1;
  if(hit!=old_hit || miss!=old_miss || wrong!=old_wrong || pre_len==0) {
    char hud[64];
    snprintf(hud,sizeof(hud),"HIT:%05d MISS:%05d WRONG:%05d",hit,miss,wrong);
    am_graphics_text(8,8,hud,COL_WHITE,COL_PURPLE);
    old_hit=hit; old_miss=miss; old_wrong=wrong;
  }
  io_write(AM_GPU_FBDRAW, 0, 0, NULL, 0, 0, true);
  if(!console_stats) return;
  static int last_hit=-1,last_miss=-1,last_wrong=-1;
  if(pre_len && last_hit==hit && last_miss==miss && last_wrong==wrong) return;
  last_hit=hit; last_miss=miss; last_wrong=wrong;
  for (int i = 0; i < pre_len; i++)
    putch('\b');
  char put_buf[64];
  sprintf(put_buf, "Hit: %d; Miss: %d; Wrong: %d", hit, miss, wrong);
  printf("%s", put_buf);
  pre_len = (int)strlen(put_buf);
}

void check_hit(char ch)
{
  int m = -1;
  for (int i = 0; i < (int)LENGTH(chars); i++)
  {
    struct character *c = &chars[i];
    if (ch == c->ch && c->v > 0 && (m < 0 || c->y > chars[m].y))
    {
      m = i;
    }
  }
  if (m == -1)
  {
    wrong++;
    audio_game_effect(SFX_TYPE_WRONG);
  }
  else
  {
    hit++;
    audio_game_effect(SFX_TYPE_HIT);
    chars[m].v = -(screen_h - CHAR_H + 1) / (FPS);
  }
}

void video_init()
{
  screen_w = io_read(AM_GPU_CONFIG).width;
  screen_h = io_read(AM_GPU_CONFIG).height;

  extern const unsigned char font[];
  for (int i = 0; i < CHAR_W * CHAR_H; i++)
    blank[i] = COL_PURPLE;

  /* 底色由 prepare_color 一次准备，避免逐字块重新覆盖整屏。 */
  for (int ch = 0; ch < 26; ch++)
  {
    const unsigned char *c = &font[CHAR_H * ch];
    for (int i = 0, y = 0; y < CHAR_H; y++)
      for (int x = 0; x < CHAR_W; x++, i++)
      {
        int t = (c[y] >> (CHAR_W - x - 1)) & 1;
        texture[WHITE][ch][i] = t ? COL_WHITE : COL_PURPLE;
        texture[GREEN][ch][i] = t ? COL_GREEN : COL_PURPLE;
        texture[RED][ch][i] = t ? COL_RED : COL_PURPLE;
      }
  }
}

char lut[256] = {
    [AM_KEY_A] = 'A',
    [AM_KEY_B] = 'B',
    [AM_KEY_C] = 'C',
    [AM_KEY_D] = 'D',
    [AM_KEY_E] = 'E',
    [AM_KEY_F] = 'F',
    [AM_KEY_G] = 'G',
    [AM_KEY_H] = 'H',
    [AM_KEY_I] = 'I',
    [AM_KEY_J] = 'J',
    [AM_KEY_K] = 'K',
    [AM_KEY_L] = 'L',
    [AM_KEY_M] = 'M',
    [AM_KEY_N] = 'N',
    [AM_KEY_O] = 'O',
    [AM_KEY_P] = 'P',
    [AM_KEY_Q] = 'Q',
    [AM_KEY_R] = 'R',
    [AM_KEY_S] = 'S',
    [AM_KEY_T] = 'T',
    [AM_KEY_U] = 'U',
    [AM_KEY_V] = 'V',
    [AM_KEY_W] = 'W',
    [AM_KEY_X] = 'X',
    [AM_KEY_Y] = 'Y',
    [AM_KEY_Z] = 'Z',
};

int am_typing_game(bool choose_speed)
{
  int result=0;
  typing_previous_count=0;
  pre_len = 0; hit=miss=wrong=0; speed=2;
  srand((unsigned int)io_read(AM_TIMER_UPTIME).us);
  spawn_on_right = (rand() & 1) != 0;
  
  if(choose_speed) {
    printf("type a number to choose speed\n");
    printf("fast : 1\n");
    printf("medium : 2\n");
    printf("slow : 3\n");
    printf("Type 'ESC' to exit\n");
    while(1) {
      AM_INPUT_KEYBRD_T ev = io_read(AM_INPUT_KEYBRD);
      if(!ev.keydown) continue;
      if(ev.keycode == AM_KEY_ESCAPE) goto ret;
      if(ev.keycode == AM_KEY_1) { speed=1; break; }
      if(ev.keycode == AM_KEY_2) { speed=2; break; }
      if(ev.keycode == AM_KEY_3) { speed=3; break; }
    }
    printf("Preparing game...\n");
  }
  memset(chars, 0, sizeof(chars));
  if(!am_graphics_prepare_color(COL_PURPLE)) { result=1; goto ret; }
  video_init();
  /* 首次 render 先绘制计分栏，再在帧边界开启图形，避免裸底色首帧。 */
  render(choose_speed);
  if(!am_graphics_ok()) { result=1; goto ret; }
  
  uint64_t begin_us = io_read(AM_TIMER_UPTIME).us;
  

  int current = 0, rendered = 0;
  while (1)
  {
    int frames = (int)((io_read(AM_TIMER_UPTIME).us - begin_us) / (1000000u / FPS));

    for (; current < frames; current++)
    {
      game_logic_update(current);
    }

    while (1)
    {
      AM_INPUT_KEYBRD_T ev = io_read(AM_INPUT_KEYBRD);
      if (ev.keycode == AM_KEY_NONE)
        break;
      if (ev.keydown && ev.keycode == AM_KEY_ESCAPE)
        goto ret;
      if (ev.keydown && ev.keycode>=0 && ev.keycode<256 && lut[ev.keycode])
      {
        check_hit(lut[ev.keycode]);
      }
    };

    if (current > rendered)
    {
      render(choose_speed);
      if(!am_graphics_ok()) { result=1; goto ret; }
      rendered = current;
    }
  }

ret:
  audio_game_effect(SFX_STOP);
  if(!am_graphics_end()) result=1;
  if(choose_speed) putch('\n');
  return result;
}
