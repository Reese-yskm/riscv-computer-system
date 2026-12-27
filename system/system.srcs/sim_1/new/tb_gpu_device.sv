// 仿真模块 | tb_gpu_device.sv | 检查图形设备访问
`timescale 1ns / 1ps
`include "soc_defs.vh"

// ============================================================
// 图形目标自检：真实互连第 8 路、字节掩码、调色板和 VGA 两拍对齐。
// 测试源已准备，本轮不启动行为仿真。
// ============================================================
module tb_gpu_device;
    reg clk=0, reset=1;
    always #10 clk=~clk;
    reg qv=0,qw=0,sr=1;
    reg [31:0] qa=0,qd=0;
    reg [3:0] qm=0;
    wire qr,sv,se;
    wire [31:0] sd;
    wire [8:0] dqv,dqr,dqw,dsv,dsr,dse;
    wire [287:0] dqa,dqd,dsd;
    wire [35:0] dqm;
    soc_interconnect #(.SLAVE_ENABLE(9'h100)) bus(
        .clk(clk),.reset(reset),.loader_write_enable(1'b0),
        .cpu_req_valid(qv),.cpu_req_ready(qr),.cpu_req_addr(qa),
        .cpu_req_write(qw),.cpu_req_wdata(qd),.cpu_req_wstrb(qm),
        .cpu_rsp_valid(sv),.cpu_rsp_ready(sr),.cpu_rsp_rdata(sd),.cpu_rsp_error(se),
        .dev_req_valid(dqv),.dev_req_ready(dqr),.dev_req_addr(dqa),
        .dev_req_write(dqw),.dev_req_wdata(dqd),.dev_req_wstrb(dqm),
        .dev_rsp_valid(dsv),.dev_rsp_ready(dsr),.dev_rsp_rdata(dsd),.dev_rsp_error(dse)
    );
    assign dqr[7:0]=0; assign dsv[7:0]=0; assign dse[7:0]=0; assign dsd[255:0]=0;
    reg manual=1;
    reg [9:0] test_x=1023,test_y=1023;
    reg test_vsync=1;
    wire [9:0] vga_x,vga_y;
    wire [9:0] x=manual?test_x:vga_x, y=manual?test_y:vga_y;
    wire hs,vs,active,enabled;
    wire [11:0] pixel;
    wire [3:0] red,green,blue;
    gpu_device dut(
        .clk(clk),.reset(reset),.req_valid(dqv[8]),.req_ready(dqr[8]),
        .req_addr(dqa[256 +: 32]),.req_write(dqw[8]),
        .req_wdata(dqd[256 +: 32]),.req_wstrb(dqm[32 +: 4]),
        .rsp_valid(dsv[8]),.rsp_ready(dsr[8]),.rsp_rdata(dsd[256 +: 32]),.rsp_error(dse[8]),
        .h_addr(x),.v_addr(y),.vsync(manual?test_vsync:vs),
        .graphics_enable(enabled),.pixel_data(pixel)
    );
    vga_ctrl scan(
        .clk(clk),.reset(reset),.pixel_data(enabled?pixel:12'hf0f),
        .h_addr(vga_x),.v_addr(vga_y),.vga_r(red),.vga_g(green),.vga_b(blue),
        .hsync(hs),.vsync(vs),.video_active(active)
    );
    integer checks=0, errors=0, count, n, stream_count=0;
    reg monitor=0;
    reg [31:0] value;
    task automatic check(input logic ok,input string message);
        checks++;
        if(ok!==1'b1) begin errors++; if(errors<20) $display("FAIL %0t: %s",$time,message); end
    endtask
    task automatic access(input bit wr,input logic [31:0] address,data,
                          input logic [3:0] mask,input bit error_expected,
                          output logic [31:0] result);
        integer cycles;
        @(negedge clk); qv=1; qw=wr; qa=address; qd=data; qm=mask; sr=0;
        cycles=0;
        while(!qr && cycles<100) begin @(negedge clk); cycles++; end
        check(qr,"request timeout");
        @(negedge clk); qv=0;
        cycles=0;
        while(!sv && cycles<100) begin @(negedge clk); cycles++; end
        check(sv && se==error_expected,"response status"); result=sd;
        repeat(3) begin
            @(negedge clk); check(sv && sd===result && se==error_expected,"response held under backpressure");
        end
        sr=1; @(negedge clk);
    endtask
    task automatic wr(input logic [31:0] a,d,input logic [3:0] mask,input bit bad);
        logic [31:0] ignored; access(1,a,d,mask,bad,ignored);
    endtask
    task automatic rd(input logic [31:0] a,expected);
        logic [31:0] actual; access(0,a,0,0,0,actual); check(actual===expected,"readback");
    endtask
    task automatic sample(input logic [9:0] px,py,input logic [11:0] expected);
        @(negedge clk); test_x=px; test_y=py;
        repeat(2) @(negedge clk); check(pixel===expected,"two-stage pixel sample");
    endtask
    function automatic [11:0] expected_color(input logic [9:0] px,py);
        begin
            expected_color=0;
            if(py==0) case(px)
                0: expected_color=12'h123;
                1: expected_color=12'hf00;
                2: expected_color=12'h789;
                3: expected_color=12'habc;
            endcase
            if(px==639 && py==479) expected_color=12'h456;
        end
    endfunction
    reg [11:0] expected_d1=0,expected_d2=0;
    reg valid_d1=0,valid_d2=0;
    always @(posedge clk) begin
        if(reset || !monitor) begin
            expected_d1<=0; expected_d2<=0; valid_d1<=0; valid_d2<=0;
        end else begin
            expected_d1<=expected_color(vga_x,vga_y); expected_d2<=expected_d1;
            valid_d1<=vga_x<640 && vga_y<480; valid_d2<=valid_d1;
            #1;
            check(active===valid_d2,"VGA active pipeline");
            check({red,green,blue}===(valid_d2?expected_d2:12'd0),"VGA RGB/blanking alignment");
            if(active) stream_count++;
        end
    end
    initial begin
        repeat(6) @(negedge clk); reset=0;
        rd(`SOC_GPU_BASE,0); rd(`SOC_GPU_BASE+4,640); rd(`SOC_GPU_BASE+8,480);
        rd(`SOC_GPU_BASE+12,32'h410);
        wr(`SOC_GPU_BASE+32'h40+9*4,32'h123,15,0);
        wr(`SOC_GPU_BASE+32'h40+10*4,32'h456,15,0);
        wr(`SOC_GPU_BASE+32'h40+11*4,32'h789,15,0);
        wr(`SOC_GPU_BASE+32'h40+12*4,32'habc,15,0);
        wr(`SOC_GPU_BASE+32'h40+3*4,32'hf00,15,0);
        wr(`SOC_GPU_FB_BASE,32'h0c0b0a09,15,0); rd(`SOC_GPU_FB_BASE,32'h0c0b0a09);
        wr(`SOC_GPU_FB_BASE,32'h0000f300,2,0); rd(`SOC_GPU_FB_BASE,32'h0c0b0309);
        wr(`SOC_GPU_FB_BASE+`SOC_GPU_FB_BYTES-4,32'h0a000000,8,0);
        rd(`SOC_GPU_FB_BASE+`SOC_GPU_FB_BYTES-4,32'h0a000000);
        wr(`SOC_GPU_BASE,1,15,0); rd(`SOC_GPU_BASE,1);
        sample(0,0,12'h123); sample(1,0,12'hf00); sample(2,0,12'h789);
        sample(3,0,12'habc); sample(639,479,12'h456); sample(1023,1023,0);
        wr(`SOC_GPU_BASE,2,15,1); wr(`SOC_GPU_BASE,0,1,1); rd(`SOC_GPU_BASE,1);
        wr(`SOC_GPU_BASE+4,0,15,1);
        access(0,`SOC_GPU_BASE+32'h20,0,0,1,value);
        access(0,`SOC_GPU_FB_BASE+`SOC_GPU_FB_BYTES,0,0,1,value);
        access(0,`SOC_GPU_FB_BASE+1,0,0,1,value);
        access(0,`SOC_GPIO_BASE,0,0,1,value); // 未启用目标立即报错。
        test_vsync=0; repeat(5) @(negedge clk); rd(`SOC_GPU_BASE+16,1);
        // 从帧起点开始检查完整扫描，两个系统周期对应一个像素。
        reset=1; repeat(4) @(negedge clk); reset=0;
        rd(`SOC_GPU_BASE,0); rd(`SOC_GPU_FB_BASE,32'h0c0b0309);
        wr(`SOC_GPU_BASE+32'h40+9*4,32'h123,15,0);
        wr(`SOC_GPU_BASE+32'h40+10*4,32'h456,15,0);
        wr(`SOC_GPU_BASE+32'h40+11*4,32'h789,15,0);
        wr(`SOC_GPU_BASE+32'h40+12*4,32'habc,15,0);
        wr(`SOC_GPU_BASE+32'h40+3*4,32'hf00,15,0);
        wr(`SOC_GPU_BASE,1,15,0);
        manual=0;
        while(scan.h_count!=0 || scan.v_count!=0) @(negedge clk);
        monitor=1;
        repeat(800*525*2) @(negedge clk);
        monitor=0;
        check(stream_count==640*480*2,"one full visible frame at 25 MHz pixels");
        $display("Checks: %0d Errors: %0d",checks,errors);
        if(errors) $fatal(1,"RESULT: FAIL");
        $display("RESULT: PASS"); $finish;
    end
    initial begin #50_000_000; $fatal(1,"GPU test timeout"); end
endmodule
