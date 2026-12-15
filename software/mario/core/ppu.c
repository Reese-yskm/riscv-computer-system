#include "ppu.h"
#include "cpu.h"
#include "fce.h"
#include "memory.h"
#include "api.h"
#include <klib.h>

extern const mario_api *mario_host;
uint32_t ppu_cpu_us, ppu_work_us;

PPU_STATE ppu;

static bool ppu_2007_first_read;
static byte ppu_addr_latch;
static byte PPU_SPRRAM[0x100];
static byte PPU_RAM[0x4000];
static bool ppu_sprite_hit_occured = false;
static byte ppu_latch;

// PPU Constants
static const word ppu_base_nametable_addresses[4] = { 0x2000, 0x2400, 0x2800, 0x2C00 };

// For sprite-0-hit checks
/* Sprite-zero overlap only uses the current scanline. */
static uint32_t background_opaque[8];

// Precalculated tile high and low bytes addition for pattern tables
/* Spread each source bit into a two-bit field: 512 bytes instead of 1 MiB. */
static word pattern_bits[256];
static inline byte pattern(byte l, byte h, int x) {
  return (byte)(((pattern_bits[l] | (pattern_bits[h] << 1)) >> (2*x)) & 3);
}


// PPUCTRL Functions

word ppu_base_nametable_address()           { return ppu_base_nametable_addresses[ppu.PPUCTRL & 0x3];  }
byte ppu_vram_address_increment()           { return common_bit_set(ppu.PPUCTRL, 2) ? 32 : 1;          }
word ppu_sprite_pattern_table_address()     { return common_bit_set(ppu.PPUCTRL, 3) ? 0x1000 : 0x0000; }
word ppu_background_pattern_table_address() { return common_bit_set(ppu.PPUCTRL, 4) ? 0x1000 : 0x0000; }
byte ppu_sprite_height()                    { return common_bit_set(ppu.PPUCTRL, 5) ? 16 : 8;          }
bool ppu_generates_nmi()                    { return common_bit_set(ppu.PPUCTRL, 7);                   }

// PPUMASK Functions

bool ppu_renders_grayscale()                { return common_bit_set(ppu.PPUMASK, 0); }
bool ppu_shows_background_in_leftmost_8px() { return common_bit_set(ppu.PPUMASK, 1); }
bool ppu_shows_sprites_in_leftmost_8px()    { return common_bit_set(ppu.PPUMASK, 2); }
bool ppu_shows_background()                 { return common_bit_set(ppu.PPUMASK, 3); }
bool ppu_shows_sprites()                    { return common_bit_set(ppu.PPUMASK, 4); }
bool ppu_intensifies_reds()                 { return common_bit_set(ppu.PPUMASK, 5); }
bool ppu_intensifies_greens()               { return common_bit_set(ppu.PPUMASK, 6); }
bool ppu_intensifies_blues()                { return common_bit_set(ppu.PPUMASK, 7); }

void ppu_set_renders_grayscale(bool yesno)                { common_modify_bitb(&ppu.PPUMASK, 0, yesno); }
void ppu_set_shows_background_in_leftmost_8px(bool yesno) { common_modify_bitb(&ppu.PPUMASK, 1, yesno); }
void ppu_set_shows_sprites_in_leftmost_8px(bool yesno)    { common_modify_bitb(&ppu.PPUMASK, 2, yesno); }
void ppu_set_shows_background(bool yesno)                 { common_modify_bitb(&ppu.PPUMASK, 3, yesno); }
void ppu_set_shows_sprites(bool yesno)                    { common_modify_bitb(&ppu.PPUMASK, 4, yesno); }
void ppu_set_intensifies_reds(bool yesno)                 { common_modify_bitb(&ppu.PPUMASK, 5, yesno); }
void ppu_set_intensifies_greens(bool yesno)               { common_modify_bitb(&ppu.PPUMASK, 6, yesno); }
void ppu_set_intensifies_blues(bool yesno)                { common_modify_bitb(&ppu.PPUMASK, 7, yesno); }

// PPUSTATUS Functions

bool ppu_sprite_overflow()               { return common_bit_set(ppu.PPUSTATUS, 5); }
bool ppu_sprite_0_hit()                  { return common_bit_set(ppu.PPUSTATUS, 6); }
bool ppu_in_vblank()                     { return common_bit_set(ppu.PPUSTATUS, 7); }

void ppu_set_sprite_overflow(bool yesno) { common_modify_bitb(&ppu.PPUSTATUS, 5, yesno); }
void ppu_set_sprite_0_hit(bool yesno)    { common_modify_bitb(&ppu.PPUSTATUS, 6, yesno); }
void ppu_set_in_vblank(bool yesno)       { common_modify_bitb(&ppu.PPUSTATUS, 7, yesno); }


// RAM

word ppu_get_real_ram_address(word address) {
  if (address < 0x2000) { return address; }
  else if (address < 0x3F00) {
    if (address < 0x3000) { return address; }
    else { return address; }
  }
  else if (address < 0x4000) {
    address = 0x3F00 | (address & 0x1F);
    if (address == 0x3F10 || address == 0x3F14 || address == 0x3F18 || address == 0x3F1C)
      address -= 0x10;
    return address;
  }
  return 0xFFFF;
}

byte ppu_ram_read(word address) {
  return PPU_RAM[ppu_get_real_ram_address(address)];
}

void ppu_ram_write(word address, byte data) {
  PPU_RAM[ppu_get_real_ram_address(address)] = data;
}

// 3F01 = 0F (00001111)
// 3F02 = 2A (00101010)
// 3F03 = 09 (00001001)
// 3F04 = 07 (00000111)
// 3F05 = 0F (00001111)
// 3F06 = 30 (00110000)
// 3F07 = 27 (00100111)
// 3F08 = 15 (00010101)
// 3F09 = 0F (00001111)
// 3F0A = 30 (00110000)
// 3F0B = 02 (00000010)
// 3F0C = 21 (00100001)
// 3F0D = 0F (00001111)
// 3F0E = 30 (00110000)
// 3F0F = 00 (00000000)
// 3F11 = 0F (00001111)
// 3F12 = 16 (00010110)
// 3F13 = 12 (00010010)
// 3F14 = 37 (00110111)
// 3F15 = 0F (00001111)
// 3F16 = 12 (00010010)
// 3F17 = 16 (00010110)
// 3F18 = 37 (00110111)
// 3F19 = 0F (00001111)
// 3F1A = 17 (00010111)
// 3F1B = 11 (00010001)
// 3F1C = 35 (00110101)
// 3F1D = 0F (00001111)
// 3F1E = 17 (00010111)
// 3F1F = 11 (00010001)
// 3F20 = 2B (00101011)


// Rendering

static void ppu_draw_background_scanline(bool mirror, bool track_hit) {
  unsigned base=ppu_base_nametable_address()+(mirror?0x400u:0);
  unsigned tile_row=(unsigned)ppu.scanline>>3;
  unsigned pattern_row=(unsigned)ppu.scanline&7u;
  int scroll=(mirror?256:0)-ppu.PPUSCROLL_X;
  for(int tile_x=ppu_shows_background_in_leftmost_8px()?0:1;tile_x<32;tile_x++) {
    int start=tile_x*8+scroll;
    if(start>=SCR_W) break;
    if(start<=-8) continue;
    int tile=ppu_ram_read((word)(base+(unsigned)tile_x+tile_row*32));
    unsigned addr=ppu_background_pattern_table_address()+16u*(unsigned)tile+pattern_row;
    byte l=ppu_ram_read((word)addr),h=ppu_ram_read((word)(addr+8));
    if(!(l|h)) continue;
    unsigned palette_address=0;
    if(fce_capture_frame) {
      unsigned attr=ppu_ram_read((word)(base+0x3c0u+(unsigned)(tile_x>>2)
                                  +((unsigned)ppu.scanline>>5)*8u));
      unsigned shift=((ppu.scanline&16)?4u:0u)+((tile_x&2)?2u:0u);
      palette_address=0x3f00u+(((attr>>shift)&3u)<<2);
    }
    if(track_hit) {
      /* Convert NES bit order once and OR the eight opaque pixels as a tile. */
      unsigned mask=l|h;
      mask=((mask&0x55u)<<1)|((mask>>1)&0x55u);
      mask=((mask&0x33u)<<2)|((mask>>2)&0x33u);
      mask=((mask&15u)<<4)|(mask>>4);
      if(start<0) {
        background_opaque[0]|=mask>>(unsigned)-start;
      } else {
        unsigned block=(unsigned)start>>5, shift=(unsigned)start&31u;
        background_opaque[block]|=mask<<shift;
        if(shift>24u && block<7u) background_opaque[block+1]|=mask>>(32u-shift);
      }
    }
    if(!fce_capture_frame) continue;
    for(int x=0;x<8;x++) {
      unsigned px=(unsigned)(start+x);
      if(px>=SCR_W) continue;
      byte color=pattern(l,h,7-x);
      if(color) draw((int)px,ppu.scanline+1,ppu_ram_read((word)(palette_address+color)));
    }
  }
}

void ppu_draw_sprite_scanline() {
  int scanline_sprite_count = 0;
  int n;
  for (n = 0; n < 0x100; n += 4) {
    byte sprite_x = PPU_SPRRAM[n + 3];
    byte sprite_y = PPU_SPRRAM[n];

    // Skip if sprite not on scanline
    if (sprite_y > ppu.scanline || sprite_y + ppu_sprite_height() < ppu.scanline)
      continue;

    scanline_sprite_count++;

    // PPU can't render > 8 sprites
    if (scanline_sprite_count > 8) {
      ppu_set_sprite_overflow(true);
      // break;
    }

    if(!fce_capture_frame && (n!=0 || ppu_sprite_hit_occured || !ppu_shows_background()))
      continue;

    bool vflip = PPU_SPRRAM[n + 2] & 0x80;
    bool hflip = PPU_SPRRAM[n + 2] & 0x40;

    word tile_address = ppu_sprite_pattern_table_address() + 16 * PPU_SPRRAM[n + 1];
    int y_in_tile = ppu.scanline & 0x7;
    byte l = ppu_ram_read(tile_address + (vflip ? (7 - y_in_tile) : y_in_tile));
    byte h = ppu_ram_read(tile_address + (vflip ? (7 - y_in_tile) : y_in_tile) + 8);

    byte palette_attribute = PPU_SPRRAM[n + 2] & 0x3;
    word palette_address = 0x3F10 + (palette_attribute << 2);
    int x;
    for (x = 0; x < 8; x ++) {
      int color = hflip ? pattern(l,h,x) : pattern(l,h,7-x);

      // Color 0 is transparent
      if (color != 0) {
        int screen_x = sprite_x + x;
        if(fce_capture_frame)
          draw(screen_x,sprite_y+y_in_tile+1,ppu_ram_read((word)(palette_address+color)));
        if(ppu_shows_background() && !ppu_sprite_hit_occured && n==0 && screen_x<255 &&
           (background_opaque[screen_x>>5]&(1u<<(screen_x&31)))) {
          ppu_set_sprite_0_hit(true);
          ppu_sprite_hit_occured = true;
        }
      }
    }
  }
}

// PPU Lifecycle

void ppu_run(int cycles) {
  while (cycles-- > 0) { ppu_cycle(); }
}

void ppu_cycle() {
  /* Time the interpreter and scanline work separately from frame presentation. */
  uint32_t begin = mario_host->time_us();
  if (!ppu.ready && cpu_clock() > 29658)
    ppu.ready = true;

  uint32_t cpu_begin = mario_host->time_us();
  cpu_run(256);
  uint32_t cpu_us = mario_host->time_us() - cpu_begin;

  ppu.scanline++;

  if(ppu.scanline>=0 && ppu.scanline<SCR_H && ppu_shows_background()) {
    /* Preserve sprite-zero hit on frames that are not sent to the screen. */
    bool track_hit=!ppu_sprite_hit_occured;
    if(track_hit) for(unsigned i=0;i<8;i++) background_opaque[i]=0;
    if(fce_capture_frame || track_hit) {
      ppu_draw_background_scanline(false,track_hit);
      ppu_draw_background_scanline(true,track_hit);
    }
  }

  cpu_begin = mario_host->time_us();
  cpu_run(85 - 16);
  cpu_us += mario_host->time_us() - cpu_begin;

  if (ppu.scanline < SCR_H && ppu_shows_sprites()) {
    ppu_draw_sprite_scanline();
  }

  cpu_begin = mario_host->time_us();
  cpu_run(16);
  cpu_us += mario_host->time_us() - cpu_begin;

  bool frame_complete = ppu.scanline == 262;
  if (ppu.scanline == 241) {
    ppu_set_in_vblank(true);
    ppu_set_sprite_0_hit(false);
    cpu_interrupt();
  }
  else if (frame_complete) {
    ppu.scanline = -1;
    ppu_sprite_hit_occured = false;
    ppu_set_in_vblank(false);
  }

  ppu_cpu_us += cpu_us;
  ppu_work_us += (uint32_t)(mario_host->time_us() - begin) - cpu_us;
  if (frame_complete) fce_update_screen();
}

void ppu_copy(word address, byte *source, int length) {
  memcpy(&PPU_RAM[address], source, length);
}

byte ppuio_read(word address) {
  ppu.PPUADDR &= 0x3FFF;
  switch (address & 7) {
    case 2:
      {
        byte value = ppu.PPUSTATUS;
        ppu_set_in_vblank(false);
        ppu_set_sprite_0_hit(false);
        ppu.scroll_received_x = 0;
        ppu.PPUSCROLL = 0;
        ppu.addr_received_high_byte = 0;
        ppu_latch = value;
        ppu_addr_latch = 0;
        ppu_2007_first_read = true;
        return value;
      }
    case 4: return ppu_latch = PPU_SPRRAM[ppu.OAMADDR];
    case 7:
      {
        byte data;

        if (ppu.PPUADDR < 0x3F00) {
          data = ppu_latch = ppu_ram_read(ppu.PPUADDR);
        }
        else {
          data = ppu_ram_read(ppu.PPUADDR);
          ppu_latch = 0;
        }

        if (ppu_2007_first_read) {
          ppu_2007_first_read = false;
        }
        else {
          ppu.PPUADDR += ppu_vram_address_increment();
        }
        return data;
      }
    default: return 0xFF;
  }
}

void ppuio_write(word address, byte data) {
  address &= 7;
  ppu_latch = data;
  ppu.PPUADDR &= 0x3FFF;
  switch(address) {
    case 0: if (ppu.ready) ppu.PPUCTRL = data; break;
    case 1: if (ppu.ready) ppu.PPUMASK = data; break;
    case 3: ppu.OAMADDR = data; break;
    case 4: PPU_SPRRAM[ppu.OAMADDR++] = data; break;
    case 5:
            {
              if (ppu.scroll_received_x)
                ppu.PPUSCROLL_Y = data;
              else
                ppu.PPUSCROLL_X = data;

              ppu.scroll_received_x ^= 1;
              break;
            }
    case 6:
            {
              if (!ppu.ready)
                return;

              if (ppu.addr_received_high_byte)
                ppu.PPUADDR = (ppu_addr_latch << 8) + data;
              else
                ppu_addr_latch = data;

              ppu.addr_received_high_byte ^= 1;
              ppu_2007_first_read = true;
              break;
            }
    case 7:
            {
              if (ppu.PPUADDR > 0x1FFF || ppu.PPUADDR < 0x4000) {
                ppu_ram_write(ppu.PPUADDR ^ ppu.mirroring_xor, data);
                ppu_ram_write(ppu.PPUADDR, data);
              }
              else {
                ppu_ram_write(ppu.PPUADDR, data);
              }
            }
  }
  ppu_latch = data;
}

void ppu_init() {
  ppu.PPUCTRL = ppu.PPUMASK = ppu.PPUSTATUS = ppu.OAMADDR = ppu.PPUSCROLL_X = ppu.PPUSCROLL_Y = ppu.PPUADDR = 0;
  ppu.PPUSTATUS |= 0xA0;
  ppu.PPUDATA = 0;
  ppu_2007_first_read = true;

  for(int v=0;v<256;v++) {
    word spread=0;
    for(int bit=0;bit<8;bit++) spread|=((v>>bit)&1)<<(bit*2);
    pattern_bits[v]=spread;
  }
}

void ppu_sprram_write(byte data) {
  PPU_SPRRAM[ppu.OAMADDR++] = data;
}

void ppu_set_background_color(byte color) {
}

void ppu_set_mirroring(byte mirroring) {
  ppu.mirroring = mirroring;
  ppu.mirroring_xor = 0x400 << mirroring;
}
