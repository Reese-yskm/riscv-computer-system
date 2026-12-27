// 仿真模块 | tb_boot.sv | 检查媒体包写入和音频队列
`timescale 1ns/1ps
module tb_boot;
    reg clk=0,reset=1,start=0,rv=0,last=0,br=0,wready=0,allow_fill=0;
    reg [31:0] cmd=32'h80000001;
    reg [63:0] data;
    wire busy, fault,ar,rr,aw,wv,wl,bready;
    wire [31:0] addr,wa;
    wire [7:0] len;
    wire [63:0] wd;
    reg push=0,control=0;
    wire full,running,underflow,low;
    wire [31:0] played;
    always #10 clk=~clk;
    boot_player dut(clk,reset,start,cmd,allow_fill,busy,fault,addr,ar,1'b1,data,rv,last,2'b0,rr,
                    wa,len,aw,1'b1,wd,wv,wl,wready,br,2'b0,bready);
    boot_pcm pcm(clk,reset,push,control,cmd,full,running,underflow,played,low);
    initial begin
        repeat(3) @(negedge clk);
        reset=0;start=1;
        @(negedge clk);start=0;
        wait(rr);@(negedge clk);
        for(integer i=0;i<64;i++) begin
            rv=1;last=i==63;
            case(i)
                0:data=64'h02000810;
                1:data=64'h1234;
                2:data=64'h5678;
                default:data=64'hffffffff;
            endcase
            @(negedge clk);
        end
        rv=0;last=0;
        wait(wv);repeat(3) @(negedge clk);
        if(wa!==32'h87140810 || len!==1 || wd!==64'h1234 || wl) $fatal(1,"first beat");
        wready=1;@(negedge clk);
        if(!wl || wd!==64'h5678) $fatal(1,"last beat");
        @(negedge clk);wready=0;br=1;
        @(negedge clk);br=0;
        wait(!busy);if(fault) $fatal(1,"unexpected error");
        @(negedge clk);start=1;cmd=32'h87000000;
        @(negedge clk);start=0;
        if(!fault || busy) $fatal(1,"out of bounds");
        cmd=32'h4a002af2;start=1;
        @(negedge clk);start=0;
        if(!fault || busy) $fatal(1,"fill while VGA active");
        allow_fill=1;start=1;
        @(negedge clk);start=0;
        for(integer row=0;row<600;row++) begin
            for(integer group=0;group<4;group++) begin
                if(!aw || len!==49 || wa!==(32'h87280000 + row*2048 + group*400) || ar)
                    $fatal(1,"fill address row %0d group %0d",row,group);
                @(negedge clk);
                for(integer beat=0;beat<50;beat++) begin
                    if(!wv || wd!==64'h0abc0abc0abc0abc || wl!==(beat==49))
                        $fatal(1,"fill data");
                    wready=1;@(negedge clk);
                end
                wready=0;
                if(!bready) $fatal(1,"fill response missing");
                br=1;@(negedge clk);br=0;
            end
        end
        if(busy || fault) $fatal(1,"fill completion");
        cmd=32'h4000c000;push=1;
        @(negedge clk);push=0;control=1;cmd=1;
        @(negedge clk);control=0;
        wait(played==1);if(pcm.level!==16'h7000) $fatal(1,"negative PCM");
        wait(played==2);if(pcm.level!==16'h9000) $fatal(1,"positive PCM");
        wait(underflow);@(negedge clk);cmd=0;control=1;
        @(negedge clk);if(running || played || underflow) $fatal(1,"mute");
        $display("BOOT PASS");$finish;
    end
    initial begin #5000000; $fatal(1,"timeout"); end
endmodule
