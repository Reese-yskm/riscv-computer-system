// MyOS integration of the GPL-2.0 fpganes NROM-compatible core.
// The NES runs from clock enables in the VGA domain; only cartridge uploads
// and the latched controller state cross from the system domain.
module nes_hardware(
    input wire sys_clk, sys_reset, pixel_clk, pixel_reset,
    input wire control_write, cartridge_write, pad_write,
    input wire [31:0] write_data,
    output wire [31:0] status,
    output reg active,
    output wire [11:0] rgb,
    output reg hsync, vsync,
    output wire drive_low
);
    reg request_run, mirror_vertical, prg_32k;
    reg [7:0] pad;
    (* ASYNC_REG="TRUE" *) reg [1:0] run_sync, visible_sync, running_sync;
    (* ASYNC_REG="TRUE" *) reg [9:0] controls_meta, controls;
    wire running=run_sync[1];
    assign status={30'd0,running_sync[1],visible_sync[1]};

    wire upload=cartridge_write && !request_run && status==0;
    wire [15:0] upload_addr=write_data[23:8];
    (* ram_style="block" *) reg [7:0] prg[0:32767];
    // A dual-clock BRAM keeps the system-domain loader port separate
    // from synchronous PPU reads. Upload is disabled while NES runs.
    (* ram_style="block" *) reg [7:0] chr[0:8191];
    always @(posedge sys_clk) begin
        if(sys_reset) begin
            request_run<=0; mirror_vertical<=0; prg_32k<=0; pad<=0;
            visible_sync<=0; running_sync<=0;
        end else begin
            if(control_write) begin
                request_run<=write_data[0];
                if(!request_run && status==0) begin
                    mirror_vertical<=write_data[1]; prg_32k<=write_data[2];
                end
            end
            if(pad_write) pad<=write_data[7:0];
            visible_sync<={visible_sync[0],active};
            running_sync<={running_sync[0],running};
        end
    end
    always @(posedge sys_clk) begin
        if(upload && upload_addr<32768) prg[upload_addr[14:0]]<=write_data[7:0];
        if(upload && upload_addr>=32768 && upload_addr<40960)
            chr[upload_addr[12:0]]<=write_data[7:0];
    end
    always @(posedge pixel_clk) begin
        if(pixel_reset) begin run_sync<=0;controls_meta<=0;controls<=0;end
        else begin
            run_sync<={run_sync[0],request_run};
            controls_meta<={prg_32k,mirror_vertical,pad};controls<=controls_meta;
        end
    end

    // NTSC PPU dot clock (5.369318 MHz), expressed as a fractional enable.
    reg [25:0] phase;
    wire dot=running && phase>=26'd34630682;
    always @(posedge pixel_clk)
        if(pixel_reset || !running) phase<=0;
        else if(dot) phase<=phase-26'd34630682;
        else phase<=phase+26'd5369318;

    wire [21:0] address;
    wire [7:0] memory_dout;
    wire read_cpu, read_ppu, write_mem;
    (* ram_style="distributed" *) reg [7:0] work[0:4095];
    wire [11:0] work_address={address[19],address[10:0]};
    reg [7:0] prg_q, chr_q, cpu_work_q, ppu_work_q;
    reg loaded_cpu_prg, loaded_ppu_chr;
    always @(posedge pixel_clk) if(dot) begin
        if(write_mem && address[21:20]==2'b11) work[work_address]<=memory_dout;
        if(read_cpu) begin
            prg_q<=prg[address[14:0]];
            cpu_work_q<=work[work_address];
            loaded_cpu_prg<=!address[21];
        end
        if(read_ppu) begin
            chr_q<=chr[address[12:0]];
            ppu_work_q<=work[work_address];
            loaded_ppu_chr<=address[21:20]==2'b10;
        end
    end

    wire strobe;
    wire [1:0] pad_clock;
    reg [7:0] shift_pad;
    reg last_pad_clock;
    always @(posedge pixel_clk) begin
        if(pixel_reset || !running) begin shift_pad<=0;last_pad_clock<=0;end
        else begin
            if(strobe) shift_pad<=controls[7:0];
            else if(last_pad_clock && !pad_clock[0]) shift_pad<={1'b1,shift_pad[7:1]};
            last_pad_clock<=pad_clock[0];
        end
    end
    wire [15:0] sample;
    wire [5:0] color;
    wire [8:0] dot_x,dot_y;
    NES core(.clk(pixel_clk),.reset(pixel_reset || !running),.ce(dot),
        .mapper_flags({17'd0,controls[8],5'd0,controls[9],8'd0}),
        .sample(sample),.color(color),.joypad_strobe(strobe),.joypad_clock(pad_clock),
        .joypad_data({1'b0,shift_pad[0]}),.audio_channels(5'b11111),
        .memory_addr(address),.memory_read_cpu(read_cpu),.memory_read_ppu(read_ppu),
        .memory_din_cpu(loaded_cpu_prg?prg_q:cpu_work_q),
        .memory_din_ppu(loaded_ppu_chr?chr_q:ppu_work_q),
        .memory_write(write_mem),.memory_dout(memory_dout),
        .cycle(dot_x),.scanline(dot_y),.dbgadr(),.dbgctr());

    // Pack six pixels per word. The final 4096 words use LUTRAM so
    // the combined MyOS/NES design fits the Artix-7 block RAM budget.
    (* ram_style="block" *) reg [35:0] frame_bram[0:16383];
    (* ram_style="distributed" *) reg [35:0] frame_lutram[0:4095];
    reg front, pending, capture;
    reg [14:0] write_word;
    reg [2:0] pack_index;
    reg [29:0] pack;
    wire first_dot=dot && dot_x==0 && dot_y==0;
    wire start_frame=first_dot && !pending;
    wire push_pixel=dot && dot_x<256 && dot_y<240 && (capture || start_frame);
    wire finish_frame=push_pixel && dot_x==255 && dot_y==239;

    reg [10:0] h;
    reg [9:0] v;
    wire vga_frame=h==0 && v==0;
    wire inside_image=h>=360 && h<872 && v>=87 && v<567;
    wire [10:0] dx=h-11'd360;
    wire [9:0] dy=v-10'd87;
    // Walk the packed words in raster order. 256 pixels stride by
    // 42 words and four lanes, and each source row/column is shown twice.
    reg [13:0] row_word,scan_word;
    reg [2:0] row_lane,scan_lane;
    wire first_column=h==360;
    wire [13:0] read_word=first_column?row_word:scan_word;
    wire [2:0] read_pixel=first_column?row_lane:scan_lane;
    wire [14:0] read_addr=(front?15'd10240:15'd0)+{1'b0,read_word};
    reg [35:0] bram_q,lutram_q;
    reg tail_q;
    wire [35:0] word_q=tail_q?lutram_q:bram_q;
    reg [2:0] pixel_q;
    reg image_q;
    // BGR555 palette: red is in bits [4:0]. Entry 0 occupies the lowest 15 bits.
    localparam [959:0] NES_COLORS = {
        15'h0000, 15'h0000, 15'h7f7f, 15'h7fe0, 15'h6ff7, 15'h5ff7, 15'h3ffb, 15'h3f7f,
        15'h579f, 15'h5b5e, 15'h629f, 15'h7eff, 15'h7efb, 15'h7ef7, 15'h7f94, 15'h7fff,
        15'h0000, 15'h0000, 15'h3def, 15'h6fa0, 15'h4feb, 15'h2b6b, 15'h0ff7, 15'h02ff,
        15'h229f, 15'h2dff, 15'h4d7f, 15'h7dff, 15'h7df3, 15'h7e2d, 15'h7ee7, 15'h7fff,
        15'h0000, 15'h0000, 15'h0000, 15'h4620, 15'h22a0, 15'h02a0, 15'h02e0, 15'h01f5,
        15'h097c, 15'h00ff, 15'h2c1c, 15'h641b, 15'h7d0d, 15'h7d60, 15'h7de0, 15'h5ef7,
        15'h0000, 15'h0000, 15'h0000, 15'h2d00, 15'h0160, 15'h01a0, 15'h01e0, 15'h00ca,
        15'h0051, 15'h0055, 15'h1015, 15'h4012, 15'h5ca8, 15'h5c00, 15'h7c00, 15'h3def
    };
    wire [5:0] color_index=word_q[pixel_q*6+:6];
    wire [14:0] color_bgr=NES_COLORS[color_index*15+:15];
    assign rgb=image_q?{color_bgr[4:1],color_bgr[9:6],color_bgr[14:11]}:12'd0;

    always @(posedge pixel_clk) begin
        if(pixel_reset) begin
            h<=0;v<=0;hsync<=0;vsync<=0;image_q<=0;pixel_q<=0;
            row_word<=0;row_lane<=0;scan_word<=0;scan_lane<=0;
        end else begin
            if(h==1055) begin h<=0;v<=v==627?10'd0:v+1'b1;end
            else h<=h+1'b1;
            hsync<=h>=40 && h<168;
            vsync<=v>=1 && v<5;
            image_q<=active && inside_image;
            if(vga_frame) begin row_word<=0;row_lane<=0;end
            if(inside_image) begin
                pixel_q<=read_pixel;
                if(dx[0]) begin
                    scan_lane<=read_pixel==5?3'd0:read_pixel+1'b1;
                    scan_word<=read_word+(read_pixel==5?14'd1:14'd0);
                end else if(first_column) begin
                    scan_word<=row_word;scan_lane<=row_lane;
                end
                if(h==871 && dy[0]) begin
                    row_word<=row_word+(row_lane>=2?14'd43:14'd42);
                    row_lane<=row_lane>=2?row_lane-3'd2:row_lane+3'd4;
                end
            end
        end
        if(inside_image) begin
            tail_q<=read_addr[14];
            if(read_addr[14]) lutram_q<=frame_lutram[read_addr[11:0]];
            else bram_q<=frame_bram[read_addr[13:0]];
        end
        if(push_pixel && pack_index==5) begin
            if(write_word[14]) frame_lutram[write_word[11:0]]<={color,pack};
            else frame_bram[write_word[13:0]]<={color,pack};
        end
    end

    always @(posedge pixel_clk) begin
        if(pixel_reset) begin
            active<=0;front<=0;pending<=0;capture<=0;write_word<=0;pack_index<=0;pack<=0;
        end else if(!running) begin
            if(vga_frame) active<=0;
            pending<=0;capture<=0;pack_index<=0;
        end else begin
            if(vga_frame && pending) begin
                front<=~front;pending<=0;active<=1;
            end
            if(start_frame) begin
                capture<=1;write_word<=front?15'd0:15'd10240;
            end
            if(push_pixel) begin
                if(pack_index==5) begin pack_index<=0;write_word<=write_word+1'b1;end
                else begin pack[pack_index*6+:6]<=color;pack_index<=pack_index+1'b1;end
            end
            if(finish_frame) begin pending<=1;capture<=0;end
        end
    end

    reg [16:0] density;
    always @(posedge pixel_clk)
        if(pixel_reset || !running) density<=0;
        else density<={1'b0,density[15:0]}+{1'b0,~sample[15],sample[14:0]};
    assign drive_low=!density[16];
endmodule
