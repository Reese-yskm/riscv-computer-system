// 仿真模块 | tb_ddr_multiframe.sv | 验证帧槽切换
`timescale 1ns/1ps
// ============================================================
// 双时钟显示自检：整帧像素、burst 边界、背压、错误行及配置握手。
// AXI 图案模型不等同 DDR PHY/板级时序验证。
// ============================================================
module tb_ddr_multiframe;
    reg clk=0,pclk=0,reset=1,preset=1,ready=0;
    always #10 clk=~clk;
    always #12.5 pclk=~pclk;
    reg qv=0,qw=0,sr=1;reg [31:0] qa=0,qd=0;reg [3:0] qm=15;
    wire qr,sv,se,on,hs,vs;wire [31:0] sd;wire [3:0] r,g,b;
    wire a_awid;
    wire [31:0] a_awaddr;
    wire [7:0] a_awlen;
    wire [2:0] a_awsize;
    wire [1:0] a_awburst;
    wire a_awlock;
    wire [3:0] a_awcache;
    wire [2:0] a_awprot;
    wire [3:0] a_awqos;
    wire a_awvalid;
    wire a_awready;
    wire [63:0] a_wdata;
    wire [7:0] a_wstrb;
    wire a_wlast;
    wire a_wvalid;
    wire a_wready;
    wire a_bid;
    wire [1:0] a_bresp;
    wire a_bvalid;
    wire a_bready;
    wire a_arid;
    wire [31:0] a_araddr;
    wire [7:0] a_arlen;
    wire [2:0] a_arsize;
    wire [1:0] a_arburst;
    wire a_arlock;
    wire [3:0] a_arcache;
    wire [2:0] a_arprot;
    wire [3:0] a_arqos;
    wire a_arvalid;
    wire a_arready;
    wire a_rid;
    wire [63:0] a_rdata;
    wire [1:0] a_rresp;
    wire a_rlast;
    wire a_rvalid;
    wire a_rready;
    ddr_video dut(.clk(clk),.reset(reset),.pixel_clk(pclk),.pixel_reset(preset),.ddr_ready(ready),
        .req_valid(qv),.req_ready(qr),.req_addr(qa),.req_write(qw),.req_wdata(qd),.req_wstrb(qm),
        .rsp_valid(sv),.rsp_ready(sr),.rsp_rdata(sd),.rsp_error(se),
        .display_active(on),.vga_r(r),.vga_g(g),.vga_b(b),.hsync(hs),.vsync(vs),
        .m_awid(a_awid),
        .m_awaddr(a_awaddr),
        .m_awlen(a_awlen),
        .m_awsize(a_awsize),
        .m_awburst(a_awburst),
        .m_awlock(a_awlock),
        .m_awcache(a_awcache),
        .m_awprot(a_awprot),
        .m_awqos(a_awqos),
        .m_awvalid(a_awvalid),
        .m_awready(a_awready),
        .m_wdata(a_wdata),
        .m_wstrb(a_wstrb),
        .m_wlast(a_wlast),
        .m_wvalid(a_wvalid),
        .m_wready(a_wready),
        .m_bid(a_bid),
        .m_bresp(a_bresp),
        .m_bvalid(a_bvalid),
        .m_bready(a_bready),
        .m_arid(a_arid),
        .m_araddr(a_araddr),
        .m_arlen(a_arlen),
        .m_arsize(a_arsize),
        .m_arburst(a_arburst),
        .m_arlock(a_arlock),
        .m_arcache(a_arcache),
        .m_arprot(a_arprot),
        .m_arqos(a_arqos),
        .m_arvalid(a_arvalid),
        .m_arready(a_arready),
        .m_rid(a_rid),
        .m_rdata(a_rdata),
        .m_rresp(a_rresp),
        .m_rlast(a_rlast),
        .m_rvalid(a_rvalid),
        .m_rready(a_rready));
    reg [15:0] rng=16'hba52;
    reg reading=0,rv=0,rl=0;reg [7:0] beat=0;reg [31:0] address;
    reg [63:0] data;reg [1:0] response;
    integer bursts=0,checks=0,row,x,j,buffer_id;reg measure=0;
    integer expected_buffer=0;
    reg [31:0] frame_before;
    assign a_arready=!reading && !rv && rng[0];
    assign a_rvalid=rv;assign a_rdata=data;assign a_rlast=rl;assign a_rresp=response;assign a_rid=0;
    assign a_awready=0;assign a_wready=0;assign a_bvalid=0;assign a_bresp=0;assign a_bid=0;
    function [11:0] color(input integer yy,input integer xx);
        color={yy[3:0],xx[3:0],(yy[3:0]^xx[3:0])};
    endfunction
    always @(posedge pclk)begin
        rng<={rng[14:0],rng[15]^rng[13]^rng[12]^rng[10]};
        if(preset)begin reading<=0;rv<=0;end
        else begin
            if(a_arvalid && a_arready)begin
                if(a_arlen!=199 || a_arsize!=3 || a_arburst!=1 ||
                    a_araddr[10:0]!=0 || a_araddr[11:0]+1600>4096)
                    $fatal(1,"Invalid line burst %h",a_araddr);
                reading<=1;address<=a_araddr;beat<=0;bursts=bursts+1;
            end
            if(rv && a_rready)begin
                rv<=0;
                if(rl)reading<=0;else beat<=beat+1;
            end
            if(reading && !rv && (rng[0] || rng[2]))begin
                if(address>=32'h87280000)begin row=(address-32'h87280000)>>11;buffer_id=2;end
                else if(address>=32'h87140000)begin row=(address-32'h87140000)>>11;buffer_id=1;end
                else begin row=(address-32'h80000000)>>11;buffer_id=0;end
                for(j=0;j<4;j=j+1)data[j*16+:16]<={4'b0,(color(row,beat*4+j)^(buffer_id*12'h111))};
                response<=(buffer_id==0 && row==300 && beat==50)?2'b10:0;
                rv<=1;rl<=beat==199;
            end
        end
    end
    reg [11:0] expected1=0,expected2=0;
    reg eh1,eh2,ev1,ev2;
    always @(posedge pclk)begin
        expected1<=on && dut.h_count>=216 && dut.h_count<1016 &&
            dut.v_count>=27 && dut.v_count<627 && (expected_buffer!=0 || dut.v_count!=327)
            ?(color(dut.v_count-27,dut.h_count-216)^(expected_buffer*12'h111)):0;
        expected2<=expected1;
        eh1<=dut.h_count<128;eh2<=eh1;ev1<=dut.v_count<4;ev2<=ev1;
        #1;
        if(measure)begin
            if({r,g,b}!==expected2)$fatal(1,"Pixel mismatch h=%0d v=%0d got=%h expected=%h",dut.h_count,dut.v_count,{r,g,b},expected2);
            if(hs!==eh2 || vs!==ev2)$fatal(1,"Sync/pixel phase mismatch");
            checks=checks+1;
        end
    end
    task access(input integer offset,input wr,input [31:0] value,input expected_error);
        begin
            @(negedge clk);qv=1;qw=wr;qa=32'h00900000+offset;qd=value;
            do @(posedge clk);while(!qr);
            @(negedge clk);qv=0;wait(sv);
            if(se!==expected_error)$fatal(1,"Control error offset=%h",offset);
            @(posedge clk);@(negedge clk);checks=checks+1;
        end
    endtask
    initial begin
        repeat(6)@(negedge clk);reset=0;preset=0;
        access(0,1,1,1); // 校准前拒绝开启
        ready=1;access(16,1,32'h80000004,0);access(0,1,1,1);
        access(16,1,32'h80000000,0);access(0,1,1,0);
        access(0,1,0,1); // 在途配置不能被覆盖
        wait(on);repeat(4)@(posedge clk);access(24,0,0,0);frame_before=sd;
        wait(dut.h_count==0 && dut.v_count==1);measure=1;
        wait(dut.v_count==627 && dut.h_count==1050);
        measure=0;
        if(bursts!=600)$fatal(1,"Expected 600 lines got %0d",bursts);
        if(!dut.underrun)$fatal(1,"AXI error did not set underrun");
        // 在可见区请求换帧，确认不能立即改动正在扫描的前台帧。
        wait(dut.v_count==100 && dut.h_count==0);
        access(40,1,1,0);access(44,1,1,0);access(44,1,1,1);
        access(48,0,0,0);if(sd!=32'h80000000)$fatal(1,"Front buffer changed mid-frame");
        wait(dut.base_pixel==32'h87140000);expected_buffer=1;
        repeat(6)@(posedge clk);access(52,0,0,0);if(sd!=1)$fatal(1,"Front slot acknowledgement mismatch");
        wait(dut.v_count==1 && dut.h_count==0);measure=1;
        wait(dut.v_count==627 && dut.h_count==1050);measure=0;
        wait(dut.v_count==100 && dut.h_count==0);
        access(40,1,2,0);access(44,1,1,0);
        wait(dut.base_pixel==32'h87280000);expected_buffer=2;
        repeat(6)@(posedge clk);access(52,0,0,0);if(sd!=2)$fatal(1,"Third slot acknowledgement mismatch");
        wait(dut.v_count==1 && dut.h_count==0);measure=1;
        wait(dut.v_count==627 && dut.h_count==1050);measure=0;
        access(56,0,0,0);if(sd<3)$fatal(1,"Presentation sequence did not advance");
        access(0,1,0,0);wait(!on);
        repeat(4)@(posedge clk);access(24,0,0,0);
        if(sd<=frame_before)$fatal(1,"Gray frame counter crossing mismatch");
        $display("Checks: %0d Errors: 0; line bursts: %0d",checks,bursts);
        $display("RESULT: PASS");$finish;
    end
    initial begin #180000000;$fatal(1,"DDR multiframe timeout");end
endmodule
