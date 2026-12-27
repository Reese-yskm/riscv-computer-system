/* 仿真模块 | smoke.c | 检查软件模拟器的运行路径 */
#include "../api.h"
#include <stdio.h>
#include <stdlib.h>
#include <assert.h>
#include <string.h>
extern int mario_main(const mario_api *);
extern unsigned mario_frames;
static unsigned clock_us,shown;
static int event_index;
static uint64_t title_hash,game_hash;
static const struct {unsigned frame;int key,down;} events[]={
 {110,AM_KEY_RETURN,1},{112,AM_KEY_RETURN,0},
 {330,AM_KEY_D,1},{370,AM_KEY_J,1},{380,AM_KEY_J,0},
 {450,AM_KEY_D,0}
};
static uint32_t stamp(void) {clock_us+=100;return clock_us;}
static AM_INPUT_KEYBRD_T key(void) {
 if(event_index<(int)(sizeof(events)/sizeof(events[0])) && mario_frames>=events[event_index].frame) {
  int i=event_index++;
  return (AM_INPUT_KEYBRD_T){events[i].down,events[i].key};
 }
 return (AM_INPUT_KEYBRD_T){0,AM_KEY_NONE};
}
static void output(char c) {fputc(c,stdout);}
static int show(const uint8_t *p,const uint8_t *old,const uint16_t *palette) {
 (void)old;
 uint64_t hash=1469598103934665603ull;
 unsigned seen[64]={0},colors=0;
 for(unsigned i=0;i<256*240;i++) {assert(p[i]<64);seen[p[i]]=1;hash=(hash^p[i])*1099511628211ull;}
 for(unsigned i=0;i<64;i++) colors+=seen[i];
 if(mario_frames==92) {title_hash=hash;assert(colors>5);}
 if(mario_frames==500) {
  game_hash=hash;assert(colors>5);
  FILE *f=fopen("build/mario-game.ppm","wb");assert(f);
  fprintf(f,"P6%c256 240%c255%c",10,10,10);
  for(unsigned i=0;i<256*240;i++) {
   unsigned c=palette[p[i]];
   fputc((c>>8&15)*17,f);fputc((c>>4&15)*17,f);fputc((c&15)*17,f);
  }
  fclose(f);
 }
 shown++;return 1;
}
int main(int argc,char **argv) {
 unsigned interval=argc>1?(unsigned)atoi(argv[1]):2u;
 assert(interval==1 || interval==2 || interval==4);
 mario_api api={MARIO_ABI,stamp,key,show,output,0,600,interval};
 assert(mario_main(&api)==0);
 assert(mario_frames==600 && shown==600u/interval && event_index==6);
 assert(title_hash && game_hash && title_hash!=game_hash);
 puts("Mario core smoke PASS: title, Start, gameplay, held movement and jump.");
}
