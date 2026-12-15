#include "fce.h"
#include "cpu.h"
#include "memory.h"
#include "ppu.h"
#include "psg.h"
#include <klib.h>

#include "api.h"
extern PPU_STATE ppu;
extern const mario_api *mario_host;
extern int mario_exit;
extern unsigned mario_frames,mario_draws;
static uint8_t canvas[SCR_W*SCR_H],previous[2][SCR_W*SCR_H];
static uint16_t rgb[64];
static unsigned front;
void draw(int x,int y,int idx) {
    if((unsigned)x<SCR_W && (unsigned)y<SCR_H)
        canvas[y*SCR_W+x]=(uint8_t)(idx&63);
}

typedef struct {
  char signature[4];
  byte prg_block_count;
  byte chr_block_count;
  word rom_type;
  byte reserved[8];
} ines_header;

static byte *buf;
static ines_header *fce_rom_header;

byte *romread(int size) {
  byte *ret = buf;
  buf += size;
  return ret;
}

int fce_load_rom(char *rom) {
  buf = (byte*)rom;
  fce_rom_header = (ines_header*)romread(sizeof(ines_header));

  if (memcmp(fce_rom_header->signature, "NES\x1A", 4)) {
    return -1;
  }

  mmc_id = ((fce_rom_header->rom_type & 0xF0) >> 4);

  int prg_size = fce_rom_header->prg_block_count * 0x4000;

  byte *blk = romread(prg_size);

  if (mmc_id == 0 || mmc_id == 3) {
    // if there is only one PRG block, we must repeat it twice
    if (fce_rom_header->prg_block_count == 1) {
      mmc_copy(0x8000, blk, 0x4000);
      mmc_copy(0xC000, blk, 0x4000);
    }
    else {
      mmc_copy(0x8000, blk, 0x8000);
    }
  }
  else {
    return -1;
  }

  // Copying CHR pages into MMC and PPU
  int i;
  for (i = 0; i < fce_rom_header->chr_block_count; i++) {
    byte *blk = romread(0x2000);
    mmc_append_chr_rom_page(blk);

    if (i == 0) {
      ppu_copy(0x0000, blk, 0x2000);
    }
  }

  return 0;
}

void fce_init() {
  cpu_init();
  ppu_init();
  ppu_set_mirroring(fce_rom_header->rom_type & 1);
  cpu_reset();
}


void fce_run(void) {
  for(unsigned i=0;i<64;i++)
    rgb[i]=(uint16_t)(((palette[i]>>12)&0xf00)|((palette[i]>>8)&0xf0)|((palette[i]>>4)&15));
  memset(previous,255,sizeof(previous));
  memset(canvas,0,sizeof(canvas));
  front=0;mario_frames=mario_draws=0;
  uint32_t epoch=mario_host->time_us();
  while(!mario_exit) {
    psg_detect_key();
    uint32_t begin=mario_host->time_us();
    unsigned frame=mario_frames;
    while(frame==mario_frames && !mario_exit) {
      ppu_cycle();
      if((ppu.scanline&31)==0) psg_detect_key();
    }
    if(mario_host->frame_limit && mario_frames>=mario_host->frame_limit) break;
    /* Do not skip simulation time to hide a slow target. */
    while(!mario_exit && (uint32_t)(mario_host->time_us()-begin)<16667u) psg_detect_key();
  }
  uint32_t elapsed=mario_host->time_us()-epoch;
  printf("Mario: %u simulated, %u displayed, %u ms\n",mario_frames,mario_draws,elapsed/1000u);
}
void fce_update_screen(void) {
  unsigned interval=mario_host->present_interval;
  if(!interval) interval=2;
  if(mario_frames%interval==0) {
    if(!mario_host->present(canvas,previous[front],rgb)) mario_exit=-3;
    memcpy(previous[front],canvas,sizeof(canvas));
    front^=1;mario_draws++;
  }
  mario_frames++;
  memset(canvas,ppu_ram_read(0x3f00)&63,sizeof(canvas));
}
