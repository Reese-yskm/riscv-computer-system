// NROM-only address decoder for the FPGA NES core.
// Adapted from fpganes mmu.v by Ludvig Strigeus (GPL-2.0).
module MultiMapper(input clk, ce, ppu_ce, reset,
    input [19:0] ppuflags, input [31:0] flags,
    input [15:0] prg_ain, output [21:0] prg_aout,
    input prg_read, prg_write, input [7:0] prg_din,
    output [7:0] prg_dout, input [7:0] prg_from_ram, output prg_allow,
    input chr_read, input [13:0] chr_ain, output [21:0] chr_aout,
    output [7:0] chr_dout, output has_chr_dout, output chr_allow,
    output vram_a10, vram_ce, irq);
    wire work=prg_ain<16'h2000;
    assign vram_a10=flags[14]?chr_ain[10]:chr_ain[11];
    assign vram_ce=chr_ain[13];
    assign chr_aout=vram_ce?{11'b11000000000,vram_a10,chr_ain[9:0]}:
        {9'b100000000,chr_ain[12:0]};
    assign prg_aout=work?{11'b11100000000,prg_ain[10:0]}:
        {7'd0,(flags[8] && prg_ain[14]),prg_ain[13:0]};
    assign prg_allow=work || (prg_ain[15] && !prg_write);
    assign chr_allow=1'b0;
    assign has_chr_dout=1'b0;
    assign prg_dout=0;
    assign chr_dout=0;
    assign irq=0;
endmodule
