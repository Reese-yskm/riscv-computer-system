`timescale 1ns/1ps
module tb_nes_hardware;
    reg sys_clk=0,pixel_clk=0,sys_reset=1,pixel_reset=1;
    always #10 sys_clk=~sys_clk;
    always #12.5 pixel_clk=~pixel_clk;
    reg control_write=0,cartridge_write=0,pad_write=0;
    reg [31:0] write_data=0;
    wire [31:0] status;
    wire active,hsync,vsync,drive_low;
    wire [11:0] rgb;
    nes_hardware dut(.*);

    task upload(input integer addr,input [7:0] data);
        begin
            @(negedge sys_clk);write_data=(addr<<8)|{24'd0,data};cartridge_write=1;
            @(negedge sys_clk);cartridge_write=0;
        end
    endtask

    integer packed_words=0;
    integer raster_pixels=0;
    integer tail_writes=0;
    integer tail_reads=0;
    integer source_pixel;
    reg [35:0] recorded_words[0:20479];
    reg [35:0] expected_word;
    reg check_word=0;
    reg [15:0] audio_min=16'hffff,audio_max=0;
    always @(posedge pixel_clk) begin
        if(check_word && dut.word_q!==expected_word)
            $fatal(1,"Frame bank returned the wrong packed RGB indices");
        check_word<=active && dut.inside_image;
        if(dut.push_pixel && dut.pack_index==5) begin
            packed_words<=packed_words+1;
            if(dut.write_word>=16384) tail_writes<=tail_writes+1;
            recorded_words[dut.write_word]<={dut.color,dut.pack};
        end
        if(active && dut.inside_image) begin
            expected_word<=recorded_words[dut.read_addr];
            source_pixel=(dut.dy/2)*256+dut.dx/2;
            if(dut.read_word!==source_pixel/6 || dut.read_pixel!==source_pixel%6)
                $fatal(1,"Packed raster addressing mismatch at (%0d,%0d)",dut.dx,dut.dy);
            raster_pixels<=raster_pixels+1;
            if(dut.read_addr>=16384) tail_reads<=tail_reads+1;
        end
        if(!pixel_reset && dut.image_q && $isunknown(rgb)) $fatal(1,"Undefined visible RGB");
        if(active && dut.dot) begin
            if(dut.sample<audio_min) audio_min<=dut.sample;
            if(dut.sample>audio_max) audio_max<=dut.sample;
        end
    end
    initial begin
        force dut.image_q=1'b1;
        force dut.color_index=6'h21;
        #1;
        if(rgb!==12'h3bf) $fatal(1,"Incorrect blue RGB444 palette output: %h",rgb);
        force dut.color_index=6'h16;
        #1;
        if(rgb!==12'hf30) $fatal(1,"Incorrect red RGB444 palette output: %h",rgb);
        release dut.color_index;
        release dut.image_q;
        repeat(8) @(negedge sys_clk);
        sys_reset=0;pixel_reset=0;
        // Original synthetic program: work RAM marker, controller read,
        // pulse channel tone, and a self-loop.
        upload(0,8'ha9);upload(1,8'ha5);upload(2,8'h85);upload(3,8'h00);
        upload(4,8'ha9);upload(5,8'h01);upload(6,8'h8d);upload(7,8'h16);upload(8,8'h40);
        upload(9,8'ha9);upload(10,8'h00);upload(11,8'h8d);upload(12,8'h16);upload(13,8'h40);
        upload(14,8'had);upload(15,8'h16);upload(16,8'h40);
        upload(17,8'h29);upload(18,8'h01);upload(19,8'h85);upload(20,8'h01);
        upload(21,8'ha9);upload(22,8'h01);upload(23,8'h8d);upload(24,8'h15);upload(25,8'h40);
        upload(26,8'ha9);upload(27,8'h9f);upload(28,8'h8d);upload(29,8'h00);upload(30,8'h40);
        upload(31,8'ha9);upload(32,8'h80);upload(33,8'h8d);upload(34,8'h02);upload(35,8'h40);
        upload(36,8'ha9);upload(37,8'h08);upload(38,8'h8d);upload(39,8'h03);upload(40,8'h40);
        upload(41,8'h4c);upload(42,8'h29);upload(43,8'h80);
        upload(32764,0);upload(32765,8'h80);
        upload(32768,8'h3c);
        upload(40959,8'hc3);
        if(dut.chr[0]!==8'h3c || dut.chr[8191]!==8'hc3)
            $fatal(1,"CHR upload address boundary");
        @(negedge sys_clk);write_data=1;pad_write=1;
        @(negedge sys_clk);pad_write=0;write_data=5;control_write=1;
        @(negedge sys_clk);control_write=0;
        wait(active);
        $display("First hardware frame at %0t, packed words=%0d",$time,packed_words);
        if(dut.work[2048]!==8'ha5 || dut.work[2049]!==8'h01) $fatal(1,"CPU/controller check failed");
        if(packed_words<10240) $fatal(1,"Incomplete frame became visible");
        wait(raster_pixels==2*512*480);
        if(tail_writes<4096 || tail_reads<4096*6*4)
            $fatal(1,"Frame tail bank coverage: writes=%0d reads=%0d",tail_writes,tail_reads);
        if(audio_min>=audio_max) $fatal(1,"No changing APU samples");
        $display("APU sample range %04x..%04x",audio_min,audio_max);
        @(negedge sys_clk);write_data=0;control_write=1;
        @(negedge sys_clk);control_write=0;
        wait(status==0);
        $display("NES hardware smoke PASS: CPU, input, pixel frame, APU, and return");
        $finish;
    end
    initial begin #80000000; $fatal(1,"NES hardware timeout");end
endmodule
