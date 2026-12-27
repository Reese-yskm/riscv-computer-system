// 仿真模块 | cache_test_memory.sv | 提供带背压的 AXI 存储模型
`timescale 1ns/1ps
// Cache 与 CPU 自检共用 AXI 内存模型；独立 AW/W 背压和错误注入。
module cache_test_memory(input wire clk,reset,read_error_enable,write_error_enable,
    input wire [31:0] error_address,output integer reads,bursts,writes,
    input wire s_awid,
    input wire [31:0] s_awaddr,
    input wire [7:0] s_awlen,
    input wire [2:0] s_awsize,
    input wire [1:0] s_awburst,
    input wire s_awlock,
    input wire [3:0] s_awcache,
    input wire [2:0] s_awprot,
    input wire [3:0] s_awqos,
    input wire s_awvalid,
    output wire s_awready,
    input wire [63:0] s_wdata,
    input wire [7:0] s_wstrb,
    input wire s_wlast,
    input wire s_wvalid,
    output wire s_wready,
    output wire s_bid,
    output wire [1:0] s_bresp,
    output wire s_bvalid,
    input wire s_bready,
    input wire s_arid,
    input wire [31:0] s_araddr,
    input wire [7:0] s_arlen,
    input wire [2:0] s_arsize,
    input wire [1:0] s_arburst,
    input wire s_arlock,
    input wire [3:0] s_arcache,
    input wire [2:0] s_arprot,
    input wire [3:0] s_arqos,
    input wire s_arvalid,
    output wire s_arready,
    output wire s_rid,
    output wire [63:0] s_rdata,
    output wire [1:0] s_rresp,
    output wire s_rlast,
    output wire s_rvalid,
    input wire s_rready);
    reg [63:0] memory[0:8191];
    reg [15:0] rng=16'hace1;reg ah=0,wh=0,bv=0,rv=0,reading=0,rl=0;
    reg [31:0] wa,ra;reg [63:0] wd,rd;reg [7:0] ws,left,initial_len;
    reg [2:0] rsize;reg [1:0] rr,br;reg aid,bid,rid;integer j;
    assign s_awready=!reset && !ah && !bv && rng[0];
    assign s_wready=!reset && !wh && !bv && rng[1];
    assign s_bvalid=bv;assign s_bresp=br;assign s_bid=bid;
    assign s_arready=!reset && !reading && !rv && rng[2];
    assign s_rvalid=rv;assign s_rdata=rd;assign s_rresp=rr;assign s_rlast=rl;assign s_rid=rid;
    always @(posedge clk)begin
        rng<={rng[14:0],rng[15]^rng[13]^rng[12]^rng[10]};
        if(reset)begin ah<=0;wh<=0;bv<=0;rv<=0;reading<=0;reads<=0;bursts<=0;writes<=0;end
        else begin
            if(s_awvalid && s_awready)begin
                if(s_awlen!=0 || s_awsize!=2)$fatal(1,"Expected single narrow write");
                wa<=s_awaddr;aid<=s_awid;ah<=1;
            end
            if(s_wvalid && s_wready)begin wd<=s_wdata;ws<=s_wstrb;wh<=1;end
            if(ah && wh && !bv)begin
                if(!(write_error_enable && wa==error_address))
                    for(j=0;j<8;j=j+1)if(ws[j])memory[wa[15:3]][j*8+:8]<=wd[j*8+:8];
                br<=write_error_enable && wa==error_address?2:0;
                writes<=writes+1;bv<=1;bid<=aid;ah<=0;wh<=0;
            end
            if(bv && s_bready)bv<=0;
            if(s_arvalid && s_arready)begin
                if(s_arlen!=0 && (s_arlen!=3 || s_arsize!=3 || s_araddr[4:0]!=0))
                    $fatal(1,"Invalid cache line burst");
                reading<=1;ra<=s_araddr;rid<=s_arid;left<=s_arlen;initial_len<=s_arlen;rsize<=s_arsize;
                reads<=reads+1;if(s_arlen!=0)bursts<=bursts+1;
            end
            if(reading && !rv && (rng[0] || rng[3]))begin
                rd<=memory[ra[15:3]];rl<=left==0;rv<=1;
                rr<=read_error_enable && ra[31:5]==error_address[31:5] && left==1?2:0;
            end
            if(rv && s_rready)begin
                rv<=0;
                if(rl)reading<=0;else begin left<=left-1;ra<=ra+(1<<rsize);end
            end
        end
    end
endmodule
