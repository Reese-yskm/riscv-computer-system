// 仿真模块 | tb_axi_bridge.sv | 验证桥接与背压
`timescale 1ns/1ps
// ============================================================
// AXI 桥接自检：AW/W 独立背压、响应保持、32/64 位通道、字节掩码。
// DDR 用总线内存模型代替；本测试不宣称验证 MIG 物理层。
// ============================================================
module tb_axi_bridge;
    reg clk=0,reset=1,ddr_ready=0;
    always #10 clk=~clk;
    reg req_valid=0,req_write=0,rsp_ready=0;
    reg [31:0] req_addr=0,req_wdata=0;
    reg [3:0] req_wstrb=0;
    wire req_ready,rsp_valid,rsp_error;
    wire [31:0] rsp_rdata;
    wire d_awid;
    wire [31:0] d_awaddr;
    wire [7:0] d_awlen;
    wire [2:0] d_awsize;
    wire [1:0] d_awburst;
    wire d_awlock;
    wire [3:0] d_awcache;
    wire [2:0] d_awprot;
    wire [3:0] d_awqos;
    wire d_awvalid;
    wire d_awready;
    wire [63:0] d_wdata;
    wire [7:0] d_wstrb;
    wire d_wlast;
    wire d_wvalid;
    wire d_wready;
    wire d_bid;
    wire [1:0] d_bresp;
    wire d_bvalid;
    wire d_bready;
    wire d_arid;
    wire [31:0] d_araddr;
    wire [7:0] d_arlen;
    wire [2:0] d_arsize;
    wire [1:0] d_arburst;
    wire d_arlock;
    wire [3:0] d_arcache;
    wire [2:0] d_arprot;
    wire [3:0] d_arqos;
    wire d_arvalid;
    wire d_arready;
    wire d_rid;
    wire [63:0] d_rdata;
    wire [1:0] d_rresp;
    wire d_rlast;
    wire d_rvalid;
    wire d_rready;
    wire s_awid;
    wire [31:0] s_awaddr;
    wire [7:0] s_awlen;
    wire [2:0] s_awsize;
    wire [1:0] s_awburst;
    wire s_awlock;
    wire [3:0] s_awcache;
    wire [2:0] s_awprot;
    wire [3:0] s_awqos;
    wire s_awvalid;
    wire s_awready;
    wire [63:0] s_wdata;
    wire [7:0] s_wstrb;
    wire s_wlast;
    wire s_wvalid;
    wire s_wready;
    wire s_bid;
    wire [1:0] s_bresp;
    wire s_bvalid;
    wire s_bready;
    wire s_arid;
    wire [31:0] s_araddr;
    wire [7:0] s_arlen;
    wire [2:0] s_arsize;
    wire [1:0] s_arburst;
    wire s_arlock;
    wire [3:0] s_arcache;
    wire [2:0] s_arprot;
    wire [3:0] s_arqos;
    wire s_arvalid;
    wire s_arready;
    wire s_rid;
    wire [63:0] s_rdata;
    wire [1:0] s_rresp;
    wire s_rlast;
    wire s_rvalid;
    wire s_rready;
    wire lqv,lqr,lqw,lsv,lsr,lse,dqv,dqr,dqw,dsv,dsr,dse;
    wire [31:0] lqa,lqd,lsd,dqa,dqd,dsd;
    wire [3:0] lqm,dqm;
    reg [15:0] rng=16'hace1;
    always @(posedge clk) rng<={rng[14:0],rng[15]^rng[13]^rng[12]^rng[10]};
    soc_axi_bridge dut(.clk(clk),.reset(reset),.ddr_ready(ddr_ready),
        .req_valid(req_valid),.req_ready(req_ready),.req_addr(req_addr),
        .req_write(req_write),.req_wdata(req_wdata),.req_wstrb(req_wstrb),
        .rsp_valid(rsp_valid),.rsp_ready(rsp_ready),.rsp_rdata(rsp_rdata),.rsp_error(rsp_error),
        .local_req_valid(lqv),.local_req_ready(lqr),.local_req_write(lqw),
        .local_req_addr(lqa),.local_req_wdata(lqd),.local_req_wstrb(lqm),
        .local_rsp_valid(lsv),.local_rsp_ready(lsr),.local_rsp_rdata(lsd),.local_rsp_error(lse),
        .ddr_awid(d_awid),
        .ddr_awaddr(d_awaddr),
        .ddr_awlen(d_awlen),
        .ddr_awsize(d_awsize),
        .ddr_awburst(d_awburst),
        .ddr_awlock(d_awlock),
        .ddr_awcache(d_awcache),
        .ddr_awprot(d_awprot),
        .ddr_awqos(d_awqos),
        .ddr_awvalid(d_awvalid),
        .ddr_awready(d_awready),
        .ddr_wdata(d_wdata),
        .ddr_wstrb(d_wstrb),
        .ddr_wlast(d_wlast),
        .ddr_wvalid(d_wvalid),
        .ddr_wready(d_wready),
        .ddr_bid(d_bid),
        .ddr_bresp(d_bresp),
        .ddr_bvalid(d_bvalid),
        .ddr_bready(d_bready),
        .ddr_arid(d_arid),
        .ddr_araddr(d_araddr),
        .ddr_arlen(d_arlen),
        .ddr_arsize(d_arsize),
        .ddr_arburst(d_arburst),
        .ddr_arlock(d_arlock),
        .ddr_arcache(d_arcache),
        .ddr_arprot(d_arprot),
        .ddr_arqos(d_arqos),
        .ddr_arvalid(d_arvalid),
        .ddr_arready(d_arready),
        .ddr_rid(d_rid),
        .ddr_rdata(d_rdata),
        .ddr_rresp(d_rresp),
        .ddr_rlast(d_rlast),
        .ddr_rvalid(d_rvalid),
        .ddr_rready(d_rready));
    assign s_awid=d_awid;
    assign s_awaddr=d_awaddr;
    assign s_awlen=d_awlen;
    assign s_awsize=d_awsize;
    assign s_awburst=d_awburst;
    assign s_awlock=d_awlock;
    assign s_awcache=d_awcache;
    assign s_awprot=d_awprot;
    assign s_awqos=d_awqos;
    assign s_awvalid=d_awvalid && rng[0];
    assign d_awready=s_awready && rng[0];
    assign s_wdata=d_wdata;
    assign s_wstrb=d_wstrb;
    assign s_wlast=d_wlast;
    assign s_wvalid=d_wvalid && rng[1];
    assign d_wready=s_wready && rng[1];
    assign d_bid=s_bid;
    assign d_bresp=s_bresp;
    assign d_bvalid=s_bvalid;
    assign s_bready=d_bready;
    assign s_arid=d_arid;
    assign s_araddr=d_araddr;
    assign s_arlen=d_arlen;
    assign s_arsize=d_arsize;
    assign s_arburst=d_arburst;
    assign s_arlock=d_arlock;
    assign s_arcache=d_arcache;
    assign s_arprot=d_arprot;
    assign s_arqos=d_arqos;
    assign s_arvalid=d_arvalid && rng[2];
    assign d_arready=s_arready && rng[2];
    assign d_rid=s_rid;
    assign d_rdata=s_rdata;
    assign d_rresp=s_rresp;
    assign d_rlast=s_rlast;
    assign d_rvalid=s_rvalid;
    assign s_rready=d_rready;
    axi_to_local ddr_adapter(.clk(clk),.reset(reset),
        .s_awid(s_awid),
        .s_awaddr(s_awaddr),
        .s_awlen(s_awlen),
        .s_awsize(s_awsize),
        .s_awburst(s_awburst),
        .s_awlock(s_awlock),
        .s_awcache(s_awcache),
        .s_awprot(s_awprot),
        .s_awqos(s_awqos),
        .s_awvalid(s_awvalid),
        .s_awready(s_awready),
        .s_wdata(s_wdata),
        .s_wstrb(s_wstrb),
        .s_wlast(s_wlast),
        .s_wvalid(s_wvalid),
        .s_wready(s_wready),
        .s_bid(s_bid),
        .s_bresp(s_bresp),
        .s_bvalid(s_bvalid),
        .s_bready(s_bready),
        .s_arid(s_arid),
        .s_araddr(s_araddr),
        .s_arlen(s_arlen),
        .s_arsize(s_arsize),
        .s_arburst(s_arburst),
        .s_arlock(s_arlock),
        .s_arcache(s_arcache),
        .s_arprot(s_arprot),
        .s_arqos(s_arqos),
        .s_arvalid(s_arvalid),
        .s_arready(s_arready),
        .s_rid(s_rid),
        .s_rdata(s_rdata),
        .s_rresp(s_rresp),
        .s_rlast(s_rlast),
        .s_rvalid(s_rvalid),
        .s_rready(s_rready),
        .req_valid(dqv),.req_ready(dqr),.req_write(dqw),.req_addr(dqa),.req_wdata(dqd),.req_wstrb(dqm),
        .rsp_valid(dsv),.rsp_ready(dsr),.rsp_rdata(dsd),.rsp_error(dse));
    axi_test_memory #(.BASE(0)) local_memory(clk,reset,lqv,lqr,lqa,lqw,lqd,lqm,lsv,lsr,lsd,lse);
    axi_test_memory #(.BASE(32'h80000000)) ddr_memory(clk,reset,dqv,dqr,dqa,dqw,dqd,dqm,dsv,dsr,dsd,dse);
    integer checks=0,i,j,index; reg [31:0] expected[0:127];
    reg [31:0] value,address,result,snapshot; reg [3:0] mask; reg err;
    task access(input [31:0] addr,input wr,input [31:0] data,input [3:0] strb,
                output [31:0] result,output error);
        begin
            @(negedge clk);req_valid=1;req_addr=addr;req_write=wr;req_wdata=data;req_wstrb=strb;rsp_ready=0;
            do @(posedge clk);while(!req_ready);
            @(negedge clk);req_valid=0;
            wait(rsp_valid); result=rsp_rdata;error=rsp_error;snapshot=rsp_rdata;
            repeat(4) begin @(negedge clk);
                if(!rsp_valid || rsp_rdata!==snapshot || rsp_error!==error) $fatal(1,"Response changed under backpressure");
                checks=checks+1;
            end
            rsp_ready=1;@(posedge clk);@(negedge clk);rsp_ready=0;
        end
    endtask
    initial begin
        for(i=0;i<128;i=i+1)expected[i]=0;
        repeat(5)@(posedge clk);@(negedge clk);reset=0;
        access(32'h80000000,0,0,0,result,err);
        if(!err)$fatal(1,"DDR before calibration must return an error");
        ddr_ready=1;
        for(i=0;i<600;i=i+1)begin
            index=(i*17)%128; address=(index>=64?32'h80000000:0)+(index%64)*4;
            value=32'h13579bdf^(i*32'h1020305);mask=(i%15)+1;
            access(address,1,value,mask,result,err);if(err)$fatal(1,"Write error");
            for(j=0;j<4;j=j+1)if(mask[j])expected[index][j*8+:8]=value[j*8+:8];
            access(address,0,0,0,result,err);
            if(err || result!==expected[index])$fatal(1,"Lane/strobe mismatch at %h got %h expected %h",address,result,expected[index]);
            checks=checks+1;
        end
        access(32'h88000000,0,0,0,result,err);if(!err)$fatal(1,"Out of range was accepted");
        $display("Checks: %0d Errors: 0",checks);$display("RESULT: PASS");$finish;
    end
    initial begin #5000000;$fatal(1,"AXI bridge timeout");end
endmodule
module axi_test_memory #(parameter BASE=0)(input clk,reset,input qv,output qr,
    input [31:0] qa,input qw,input [31:0] qd,input [3:0] qm,
    output reg sv,input sr,output reg [31:0] sd,output reg se);
    reg [31:0] memory[0:63];integer i;reg [2:0] delay_count;
    assign qr=!reset && !sv && delay_count==0;
    initial for(i=0;i<64;i=i+1)memory[i]=0;
    always @(posedge clk)begin
        if(reset)begin sv<=0;sd<=0;se<=0;delay_count<=0;end
        else begin
            if(sv && sr)sv<=0;
            if(delay_count!=0)begin delay_count<=delay_count-1;if(delay_count==1)sv<=1;end
            if(qv && qr)begin
                delay_count<=3;se<=qa<BASE || qa>=BASE+256;
                sd<=memory[qa[7:2]];
                if(qw && qa>=BASE && qa<BASE+256)
                    for(i=0;i<4;i=i+1)if(qm[i])memory[qa[7:2]][i*8+:8]<=qd[i*8+:8];
            end
        end
    end
endmodule
