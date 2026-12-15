#include "psg.h"
#include "api.h"
extern const mario_api *mario_host;
extern int mario_exit;
static byte buttons,latch;
static bool strobe;
static uint32_t expires[8];
static int button(int code) {
  switch(code) {
    case AM_KEY_J:case AM_KEY_Z:case AM_KEY_SPACE:return 0;
    case AM_KEY_K:case AM_KEY_X:return 1;
    case AM_KEY_U:return 2;
    case AM_KEY_I:case AM_KEY_RETURN:return 3;
    case AM_KEY_W:case AM_KEY_UP:return 4;
    case AM_KEY_S:case AM_KEY_DOWN:return 5;
    case AM_KEY_A:case AM_KEY_LEFT:return 6;
    case AM_KEY_D:case AM_KEY_RIGHT:return 7;
    default:return -1;
  }
}
byte psgio_read(word address) {
  if(address!=0x4016) return 0;
  byte value=(strobe?buttons:latch)&1;
  if(!strobe) latch=(latch>>1)|0x80;
  return value;
}
void psgio_write(word address,byte data) {
  if(address==0x4016) {
    bool next=(data&1)!=0;
    if(strobe || next) latch=buttons;
    strobe=next;
  }
}
void psg_detect_key(void) {
  if(mario_host->pulse_input) {
    uint32_t now=mario_host->time_us();
    for(int b=0;b<8;b++) if((buttons&(1u<<b)) && (int32_t)(now-expires[b])>=0)
      buttons&=(byte)~(1u<<b);
  }
  for(int i=0;i<32;i++) {
    AM_INPUT_KEYBRD_T ev=mario_host->key();
    if(ev.keycode==AM_KEY_NONE) break;
    if(ev.keydown && (ev.keycode==AM_KEY_ESCAPE || ev.keycode==AM_KEY_Q)) {mario_exit=1;break;}
    int b=button(ev.keycode);
    if(b>=0) {
      if(ev.keydown) { buttons|=(byte)(1u<<b);expires[b]=mario_host->time_us()+150000u; }
      else buttons&=(byte)~(1u<<b);
    }
  }
}
void psg_init(void) {buttons=latch=0;strobe=false;}
