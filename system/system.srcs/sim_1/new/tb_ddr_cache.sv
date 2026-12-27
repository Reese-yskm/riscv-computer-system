// 仿真模块 | tb_ddr_cache.sv | 检查缓存读写
`timescale 1ns/1ps
module tb_ddr_cache;
    reg clk=0,reset=1,invalidate=0,enabled=1;
    always #10 clk=~clk;
    reg qv=0,qw=0,sr=0;reg [31:0] qa=0,qd=0;reg [3:0] qm=0;
    wire qr,sv,se,busy;wire [31:0] sd,hits,misses;
    reg read_error=0,write_error=0;reg [31:0] error_address=0;
    wire [31:0] reads,bursts,writes;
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
    ddr_cache dut(.clk(clk),.reset(reset),.invalidate(invalidate),.enabled(enabled),
        .req_valid(qv),.req_ready(qr),.req_addr(qa),.req_write(qw),.req_wdata(qd),.req_wstrb(qm),
        .rsp_valid(sv),.rsp_ready(sr),.rsp_rdata(sd),.rsp_error(se),.busy(busy),.hit_count(hits),.miss_count(misses),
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
    cache_test_memory mem(.clk(clk),.reset(reset),.read_error_enable(read_error),.write_error_enable(write_error),
        .error_address(error_address),.reads(reads),.bursts(bursts),.writes(writes),
        .s_awid(a_awid),
        .s_awaddr(a_awaddr),
        .s_awlen(a_awlen),
        .s_awsize(a_awsize),
        .s_awburst(a_awburst),
        .s_awlock(a_awlock),
        .s_awcache(a_awcache),
        .s_awprot(a_awprot),
        .s_awqos(a_awqos),
        .s_awvalid(a_awvalid),
        .s_awready(a_awready),
        .s_wdata(a_wdata),
        .s_wstrb(a_wstrb),
        .s_wlast(a_wlast),
        .s_wvalid(a_wvalid),
        .s_wready(a_wready),
        .s_bid(a_bid),
        .s_bresp(a_bresp),
        .s_bvalid(a_bvalid),
        .s_bready(a_bready),
        .s_arid(a_arid),
        .s_araddr(a_araddr),
        .s_arlen(a_arlen),
        .s_arsize(a_arsize),
        .s_arburst(a_arburst),
        .s_arlock(a_arlock),
        .s_arcache(a_arcache),
        .s_arprot(a_arprot),
        .s_arqos(a_arqos),
        .s_arvalid(a_arvalid),
        .s_arready(a_arready),
        .s_rid(a_rid),
        .s_rdata(a_rdata),
        .s_rresp(a_rresp),
        .s_rlast(a_rlast),
        .s_rvalid(a_rvalid),
        .s_rready(a_rready));
    integer checks=0,i,before_reads;reg [31:0] result,snapshot;reg error_snapshot;
    task start(input [31:0] address,input wr,input [31:0] data,input [3:0] mask);
        begin
            @(negedge clk);qv=1;qa=address;qw=wr;qd=data;qm=mask;sr=0;
            do @(posedge clk);while(!qr);@(negedge clk);qv=0;
        end
    endtask
    task finish(input [31:0] expected,input expected_error);
        begin
            wait(sv);result=sd;snapshot=sd;error_snapshot=se;
            if(se!==expected_error || (!qw && !se && sd!==expected))$fatal(1,"Cache response mismatch addr=%h got=%h expected=%h err=%b",qa,sd,expected,se);
            repeat(4)begin @(negedge clk);if(!sv || sd!==snapshot || se!==error_snapshot)$fatal(1,"Unstable cache response");checks=checks+1;end
            sr=1;@(posedge clk);@(negedge clk);sr=0;checks=checks+1;
        end
    endtask
    task access(input [31:0] address,input wr,input [31:0] data,input [3:0] mask,input [31:0] expected,input expected_error);
        begin start(address,wr,data,mask);finish(expected,expected_error);end
    endtask
    initial begin
        for(i=0;i<8192;i=i+1)mem.memory[i]={32'hb0000000+i*2+1,32'hb0000000+i*2};
        repeat(5)@(negedge clk);reset=0;
        access(32'h80000000,0,0,0,32'hb0000000,0);
        before_reads=reads;
        access(32'h80000004,0,0,0,32'hb0000001,0);
        access(32'h8000001c,0,0,0,32'hb0000007,0);
        if(reads!=before_reads)$fatal(1,"Hit unexpectedly refilled");
        access(32'h80000004,1,32'h0000005a,1,0,0);
        access(32'h80000004,0,0,0,32'hb000005a,0);
        if(mem.memory[0][63:32]!==32'hb000005a)$fatal(1,"Write-through failed");
        access(32'h80002000,1,32'h12345678,15,0,0);
        access(32'h80000000,0,0,0,32'hb0000000,0);
        if(reads!=before_reads)$fatal(1,"Write miss evicted read line");
        access(32'h80001000,0,0,0,32'hb0000400,0);
        access(32'h80000000,0,0,0,32'hb0000000,0);
        before_reads=reads;
        start(32'h80000040,0,0,0);wait(a_rvalid);@(negedge clk);invalidate=1;
        @(negedge clk);invalidate=0;finish(32'hb0000010,0);
        access(32'h80000040,0,0,0,32'hb0000010,0);
        if(reads!=before_reads+2)$fatal(1,"Invalidated in-flight refill became valid");
        error_address=32'h80000080;read_error=1;
        access(error_address,0,0,0,0,1);read_error=0;before_reads=reads;
        access(error_address,0,0,0,32'hb0000020,0);
        if(reads!=before_reads+1)$fatal(1,"Faulting refill installed a cache line");
        write_error=1;access(error_address,1,1,15,0,1);write_error=0;before_reads=reads;
        access(error_address,0,0,0,32'hb0000020,0);
        if(reads!=before_reads+1)$fatal(1,"Write error kept cache line valid");
        @(negedge clk);enabled=0;invalidate=1;@(negedge clk);invalidate=0;
        access(32'h80000084,0,0,0,32'hb0000021,0);
        access(32'h80000085,0,0,0,0,1);
        if(bursts<7 || hits<3)$fatal(1,"Missing hit/miss exercise");
        $display("Checks: %0d Errors: 0; hits=%0d misses=%0d bursts=%0d",checks,hits,misses,bursts);
        $display("RESULT: PASS");$finish;
    end
    initial begin #2000000;$fatal(1,"Cache timeout");end
endmodule
