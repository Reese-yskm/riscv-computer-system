// 仿真模块 | tb_cache_cpu.sv | 检查缓存取指和自修改代码
`timescale 1ns/1ps
// BRAM 启动 -> DDR 运行 -> 自修改代码/FENCE.I -> 返回 BRAM。
// 同时验证 I/D refill、字节通道、存储确认与共享 DDR 仲裁。
module tb_cache_cpu;
reg clk=0,reset=1;always #10 clk=~clk;
wire iqv,iqr,isv,isr,ise;wire [31:0] iqa,isd;
wire bqv,bqr,bsv,bsr,bse;wire [31:0] bqa,bsd;
wire cqv,cqr,csv,csr,cse;wire [31:0] cqa,csd;
wire fence_i,halted,commit_valid;wire [3:0] fault;wire [31:0] fault_pc,fault_value,commit_pc,commit_instr;
wire de,ie,di,ii,db,ib;wire [31:0] dh,dm,ih,im;
wire cpu_req_valid,cpu_req_ready,cpu_req_write,cpu_rsp_valid,cpu_rsp_ready,cpu_rsp_error;wire [31:0] cpu_req_addr,cpu_req_wdata,cpu_rsp_rdata;wire [3:0] cpu_req_wstrb;
wire dc_req_valid,dc_req_ready,dc_req_write,dc_rsp_valid,dc_rsp_ready,dc_rsp_error;wire [31:0] dc_req_addr,dc_req_wdata,dc_rsp_rdata;wire [3:0] dc_req_wstrb;
wire raw_req_valid,raw_req_ready,raw_req_write,raw_rsp_valid,raw_rsp_ready,raw_rsp_error;wire [31:0] raw_req_addr,raw_req_wdata,raw_rsp_rdata;wire [3:0] raw_req_wstrb;
wire local_req_valid,local_req_ready,local_req_write,local_rsp_valid,local_rsp_ready,local_rsp_error;wire [31:0] local_req_addr,local_req_wdata,local_rsp_rdata;wire [3:0] local_req_wstrb;
    wire u_awid;
    wire [31:0] u_awaddr;
    wire [7:0] u_awlen;
    wire [2:0] u_awsize;
    wire [1:0] u_awburst;
    wire u_awlock;
    wire [3:0] u_awcache;
    wire [2:0] u_awprot;
    wire [3:0] u_awqos;
    wire u_awvalid;
    wire u_awready;
    wire [63:0] u_wdata;
    wire [7:0] u_wstrb;
    wire u_wlast;
    wire u_wvalid;
    wire u_wready;
    wire u_bid;
    wire [1:0] u_bresp;
    wire u_bvalid;
    wire u_bready;
    wire u_arid;
    wire [31:0] u_araddr;
    wire [7:0] u_arlen;
    wire [2:0] u_arsize;
    wire [1:0] u_arburst;
    wire u_arlock;
    wire [3:0] u_arcache;
    wire [2:0] u_arprot;
    wire [3:0] u_arqos;
    wire u_arvalid;
    wire u_arready;
    wire u_rid;
    wire [63:0] u_rdata;
    wire [1:0] u_rresp;
    wire u_rlast;
    wire u_rvalid;
    wire u_rready;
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
    wire i_awid;
    wire [31:0] i_awaddr;
    wire [7:0] i_awlen;
    wire [2:0] i_awsize;
    wire [1:0] i_awburst;
    wire i_awlock;
    wire [3:0] i_awcache;
    wire [2:0] i_awprot;
    wire [3:0] i_awqos;
    wire i_awvalid;
    wire i_awready;
    wire [63:0] i_wdata;
    wire [7:0] i_wstrb;
    wire i_wlast;
    wire i_wvalid;
    wire i_wready;
    wire i_bid;
    wire [1:0] i_bresp;
    wire i_bvalid;
    wire i_bready;
    wire i_arid;
    wire [31:0] i_araddr;
    wire [7:0] i_arlen;
    wire [2:0] i_arsize;
    wire [1:0] i_arburst;
    wire i_arlock;
    wire [3:0] i_arcache;
    wire [2:0] i_arprot;
    wire [3:0] i_arqos;
    wire i_arvalid;
    wire i_arready;
    wire i_rid;
    wire [63:0] i_rdata;
    wire [1:0] i_rresp;
    wire i_rlast;
    wire i_rvalid;
    wire i_rready;
    wire m_awid;
    wire [31:0] m_awaddr;
    wire [7:0] m_awlen;
    wire [2:0] m_awsize;
    wire [1:0] m_awburst;
    wire m_awlock;
    wire [3:0] m_awcache;
    wire [2:0] m_awprot;
    wire [3:0] m_awqos;
    wire m_awvalid;
    wire m_awready;
    wire [63:0] m_wdata;
    wire [7:0] m_wstrb;
    wire m_wlast;
    wire m_wvalid;
    wire m_wready;
    wire m_bid;
    wire [1:0] m_bresp;
    wire m_bvalid;
    wire m_bready;
    wire m_arid;
    wire [31:0] m_araddr;
    wire [7:0] m_arlen;
    wire [2:0] m_arsize;
    wire [1:0] m_arburst;
    wire m_arlock;
    wire [3:0] m_arcache;
    wire [2:0] m_arprot;
    wire [3:0] m_arqos;
    wire m_arvalid;
    wire m_arready;
    wire m_rid;
    wire [63:0] m_rdata;
    wire [1:0] m_rresp;
    wire m_rlast;
    wire m_rvalid;
    wire m_rready;
cpu_core cpu(.clk(clk),.reset(reset),.if_req_valid(iqv),.if_req_ready(iqr),.if_req_addr(iqa),
 .if_rsp_valid(isv),.if_rsp_ready(isr),.if_rsp_rdata(isd),.if_rsp_error(ise),
 .data_req_valid(cpu_req_valid),.data_req_ready(cpu_req_ready),.data_req_addr(cpu_req_addr),
 .data_req_write(cpu_req_write),.data_req_wdata(cpu_req_wdata),.data_req_wstrb(cpu_req_wstrb),
 .data_rsp_valid(cpu_rsp_valid),.data_rsp_ready(cpu_rsp_ready),.data_rsp_rdata(cpu_rsp_rdata),.data_rsp_error(cpu_rsp_error),
 .halted(halted),.fault_cause(fault),.fault_pc(fault_pc),.fault_value(fault_value),
 .commit_valid(commit_valid),.commit_pc(commit_pc),.commit_instr(commit_instr),.icache_invalidate(fence_i));
cached_fetch_port fetch(.clk(clk),.reset(reset),.cancel(reset),.ddr_ready(1'b1),
 .req_valid(iqv),.req_ready(iqr),.req_addr(iqa),.rsp_valid(isv),.rsp_ready(isr),.rsp_rdata(isd),.rsp_error(ise),
 .bram_req_valid(bqv),.bram_req_ready(bqr),.bram_req_addr(bqa),.bram_rsp_valid(bsv),.bram_rsp_ready(bsr),.bram_rsp_rdata(bsd),.bram_rsp_error(bse),
 .cache_req_valid(cqv),.cache_req_ready(cqr),.cache_req_addr(cqa),.cache_rsp_valid(csv),.cache_rsp_ready(csr),.cache_rsp_rdata(csd),.cache_rsp_error(cse));
cached_data_port data_front(.clk(clk),.reset(reset),.ddr_ready(1'b1),
.req_valid(cpu_req_valid),.req_ready(cpu_req_ready),.req_addr(cpu_req_addr),.req_write(cpu_req_write),.req_wdata(cpu_req_wdata),.req_wstrb(cpu_req_wstrb),.rsp_valid(cpu_rsp_valid),.rsp_ready(cpu_rsp_ready),.rsp_rdata(cpu_rsp_rdata),.rsp_error(cpu_rsp_error),.cache_req_valid(dc_req_valid),.cache_req_ready(dc_req_ready),.cache_req_addr(dc_req_addr),.cache_req_write(dc_req_write),.cache_req_wdata(dc_req_wdata),.cache_req_wstrb(dc_req_wstrb),.cache_rsp_valid(dc_rsp_valid),.cache_rsp_ready(dc_rsp_ready),.cache_rsp_rdata(dc_rsp_rdata),.cache_rsp_error(dc_rsp_error),.bypass_req_valid(raw_req_valid),.bypass_req_ready(raw_req_ready),.bypass_req_addr(raw_req_addr),.bypass_req_write(raw_req_write),.bypass_req_wdata(raw_req_wdata),.bypass_req_wstrb(raw_req_wstrb),.bypass_rsp_valid(raw_rsp_valid),.bypass_rsp_ready(raw_rsp_ready),.bypass_rsp_rdata(raw_rsp_rdata),.bypass_rsp_error(raw_rsp_error),
 .d_enabled(de),.i_enabled(ie),.d_invalidate(di),.i_invalidate(ii),.d_busy(db),.i_busy(ib),
 .d_hits(dh),.d_misses(dm),.i_hits(ih),.i_misses(im));
ddr_cache dcache(.clk(clk),.reset(reset),.invalidate(di),.enabled(de),.hit_count(dh),.miss_count(dm),.busy(db),
.req_valid(dc_req_valid),.req_ready(dc_req_ready),.req_addr(dc_req_addr),.req_write(dc_req_write),.req_wdata(dc_req_wdata),.req_wstrb(dc_req_wstrb),.rsp_valid(dc_rsp_valid),.rsp_ready(dc_rsp_ready),.rsp_rdata(dc_rsp_rdata),.rsp_error(dc_rsp_error),        .m_awid(d_awid),
        .m_awaddr(d_awaddr),
        .m_awlen(d_awlen),
        .m_awsize(d_awsize),
        .m_awburst(d_awburst),
        .m_awlock(d_awlock),
        .m_awcache(d_awcache),
        .m_awprot(d_awprot),
        .m_awqos(d_awqos),
        .m_awvalid(d_awvalid),
        .m_awready(d_awready),
        .m_wdata(d_wdata),
        .m_wstrb(d_wstrb),
        .m_wlast(d_wlast),
        .m_wvalid(d_wvalid),
        .m_wready(d_wready),
        .m_bid(d_bid),
        .m_bresp(d_bresp),
        .m_bvalid(d_bvalid),
        .m_bready(d_bready),
        .m_arid(d_arid),
        .m_araddr(d_araddr),
        .m_arlen(d_arlen),
        .m_arsize(d_arsize),
        .m_arburst(d_arburst),
        .m_arlock(d_arlock),
        .m_arcache(d_arcache),
        .m_arprot(d_arprot),
        .m_arqos(d_arqos),
        .m_arvalid(d_arvalid),
        .m_arready(d_arready),
        .m_rid(d_rid),
        .m_rdata(d_rdata),
        .m_rresp(d_rresp),
        .m_rlast(d_rlast),
        .m_rvalid(d_rvalid),
        .m_rready(d_rready));
ddr_cache #(.READ_ONLY(1)) icache(.clk(clk),.reset(reset),.invalidate(ii||fence_i),.enabled(ie),.hit_count(ih),.miss_count(im),.busy(ib),
 .req_valid(cqv),.req_ready(cqr),.req_addr(cqa),.req_write(1'b0),.req_wdata(32'b0),.req_wstrb(4'b0),
 .rsp_valid(csv),.rsp_ready(csr),.rsp_rdata(csd),.rsp_error(cse),
        .m_awid(i_awid),
        .m_awaddr(i_awaddr),
        .m_awlen(i_awlen),
        .m_awsize(i_awsize),
        .m_awburst(i_awburst),
        .m_awlock(i_awlock),
        .m_awcache(i_awcache),
        .m_awprot(i_awprot),
        .m_awqos(i_awqos),
        .m_awvalid(i_awvalid),
        .m_awready(i_awready),
        .m_wdata(i_wdata),
        .m_wstrb(i_wstrb),
        .m_wlast(i_wlast),
        .m_wvalid(i_wvalid),
        .m_wready(i_wready),
        .m_bid(i_bid),
        .m_bresp(i_bresp),
        .m_bvalid(i_bvalid),
        .m_bready(i_bready),
        .m_arid(i_arid),
        .m_araddr(i_araddr),
        .m_arlen(i_arlen),
        .m_arsize(i_arsize),
        .m_arburst(i_arburst),
        .m_arlock(i_arlock),
        .m_arcache(i_arcache),
        .m_arprot(i_arprot),
        .m_arqos(i_arqos),
        .m_arvalid(i_arvalid),
        .m_arready(i_arready),
        .m_rid(i_rid),
        .m_rdata(i_rdata),
        .m_rresp(i_rresp),
        .m_rlast(i_rlast),
        .m_rvalid(i_rvalid),
        .m_rready(i_rready));
soc_axi_bridge uncached(.clk(clk),.reset(reset),.ddr_ready(1'b1),
.req_valid(raw_req_valid),.req_ready(raw_req_ready),.req_addr(raw_req_addr),.req_write(raw_req_write),.req_wdata(raw_req_wdata),.req_wstrb(raw_req_wstrb),.rsp_valid(raw_rsp_valid),.rsp_ready(raw_rsp_ready),.rsp_rdata(raw_rsp_rdata),.rsp_error(raw_rsp_error),.local_req_valid(local_req_valid),.local_req_ready(local_req_ready),.local_req_addr(local_req_addr),.local_req_write(local_req_write),.local_req_wdata(local_req_wdata),.local_req_wstrb(local_req_wstrb),.local_rsp_valid(local_rsp_valid),.local_rsp_ready(local_rsp_ready),.local_rsp_rdata(local_rsp_rdata),.local_rsp_error(local_rsp_error),        .ddr_awid(u_awid),
        .ddr_awaddr(u_awaddr),
        .ddr_awlen(u_awlen),
        .ddr_awsize(u_awsize),
        .ddr_awburst(u_awburst),
        .ddr_awlock(u_awlock),
        .ddr_awcache(u_awcache),
        .ddr_awprot(u_awprot),
        .ddr_awqos(u_awqos),
        .ddr_awvalid(u_awvalid),
        .ddr_awready(u_awready),
        .ddr_wdata(u_wdata),
        .ddr_wstrb(u_wstrb),
        .ddr_wlast(u_wlast),
        .ddr_wvalid(u_wvalid),
        .ddr_wready(u_wready),
        .ddr_bid(u_bid),
        .ddr_bresp(u_bresp),
        .ddr_bvalid(u_bvalid),
        .ddr_bready(u_bready),
        .ddr_arid(u_arid),
        .ddr_araddr(u_araddr),
        .ddr_arlen(u_arlen),
        .ddr_arsize(u_arsize),
        .ddr_arburst(u_arburst),
        .ddr_arlock(u_arlock),
        .ddr_arcache(u_arcache),
        .ddr_arprot(u_arprot),
        .ddr_arqos(u_arqos),
        .ddr_arvalid(u_arvalid),
        .ddr_arready(u_arready),
        .ddr_rid(u_rid),
        .ddr_rdata(u_rdata),
        .ddr_rresp(u_rresp),
        .ddr_rlast(u_rlast),
        .ddr_rvalid(u_rvalid),
        .ddr_rready(u_rready));
cache_axi_arbiter arb(.clk(clk),.reset(reset),
        .s0_awid(u_awid),
        .s0_awaddr(u_awaddr),
        .s0_awlen(u_awlen),
        .s0_awsize(u_awsize),
        .s0_awburst(u_awburst),
        .s0_awlock(u_awlock),
        .s0_awcache(u_awcache),
        .s0_awprot(u_awprot),
        .s0_awqos(u_awqos),
        .s0_awvalid(u_awvalid),
        .s0_awready(u_awready),
        .s0_wdata(u_wdata),
        .s0_wstrb(u_wstrb),
        .s0_wlast(u_wlast),
        .s0_wvalid(u_wvalid),
        .s0_wready(u_wready),
        .s0_bid(u_bid),
        .s0_bresp(u_bresp),
        .s0_bvalid(u_bvalid),
        .s0_bready(u_bready),
        .s0_arid(u_arid),
        .s0_araddr(u_araddr),
        .s0_arlen(u_arlen),
        .s0_arsize(u_arsize),
        .s0_arburst(u_arburst),
        .s0_arlock(u_arlock),
        .s0_arcache(u_arcache),
        .s0_arprot(u_arprot),
        .s0_arqos(u_arqos),
        .s0_arvalid(u_arvalid),
        .s0_arready(u_arready),
        .s0_rid(u_rid),
        .s0_rdata(u_rdata),
        .s0_rresp(u_rresp),
        .s0_rlast(u_rlast),
        .s0_rvalid(u_rvalid),
        .s0_rready(u_rready),        .s1_awid(d_awid),
        .s1_awaddr(d_awaddr),
        .s1_awlen(d_awlen),
        .s1_awsize(d_awsize),
        .s1_awburst(d_awburst),
        .s1_awlock(d_awlock),
        .s1_awcache(d_awcache),
        .s1_awprot(d_awprot),
        .s1_awqos(d_awqos),
        .s1_awvalid(d_awvalid),
        .s1_awready(d_awready),
        .s1_wdata(d_wdata),
        .s1_wstrb(d_wstrb),
        .s1_wlast(d_wlast),
        .s1_wvalid(d_wvalid),
        .s1_wready(d_wready),
        .s1_bid(d_bid),
        .s1_bresp(d_bresp),
        .s1_bvalid(d_bvalid),
        .s1_bready(d_bready),
        .s1_arid(d_arid),
        .s1_araddr(d_araddr),
        .s1_arlen(d_arlen),
        .s1_arsize(d_arsize),
        .s1_arburst(d_arburst),
        .s1_arlock(d_arlock),
        .s1_arcache(d_arcache),
        .s1_arprot(d_arprot),
        .s1_arqos(d_arqos),
        .s1_arvalid(d_arvalid),
        .s1_arready(d_arready),
        .s1_rid(d_rid),
        .s1_rdata(d_rdata),
        .s1_rresp(d_rresp),
        .s1_rlast(d_rlast),
        .s1_rvalid(d_rvalid),
        .s1_rready(d_rready),        .s2_awid(i_awid),
        .s2_awaddr(i_awaddr),
        .s2_awlen(i_awlen),
        .s2_awsize(i_awsize),
        .s2_awburst(i_awburst),
        .s2_awlock(i_awlock),
        .s2_awcache(i_awcache),
        .s2_awprot(i_awprot),
        .s2_awqos(i_awqos),
        .s2_awvalid(i_awvalid),
        .s2_awready(i_awready),
        .s2_wdata(i_wdata),
        .s2_wstrb(i_wstrb),
        .s2_wlast(i_wlast),
        .s2_wvalid(i_wvalid),
        .s2_wready(i_wready),
        .s2_bid(i_bid),
        .s2_bresp(i_bresp),
        .s2_bvalid(i_bvalid),
        .s2_bready(i_bready),
        .s2_arid(i_arid),
        .s2_araddr(i_araddr),
        .s2_arlen(i_arlen),
        .s2_arsize(i_arsize),
        .s2_arburst(i_arburst),
        .s2_arlock(i_arlock),
        .s2_arcache(i_arcache),
        .s2_arprot(i_arprot),
        .s2_arqos(i_arqos),
        .s2_arvalid(i_arvalid),
        .s2_arready(i_arready),
        .s2_rid(i_rid),
        .s2_rdata(i_rdata),
        .s2_rresp(i_rresp),
        .s2_rlast(i_rlast),
        .s2_rvalid(i_rvalid),
        .s2_rready(i_rready),        .m_awid(m_awid),
        .m_awaddr(m_awaddr),
        .m_awlen(m_awlen),
        .m_awsize(m_awsize),
        .m_awburst(m_awburst),
        .m_awlock(m_awlock),
        .m_awcache(m_awcache),
        .m_awprot(m_awprot),
        .m_awqos(m_awqos),
        .m_awvalid(m_awvalid),
        .m_awready(m_awready),
        .m_wdata(m_wdata),
        .m_wstrb(m_wstrb),
        .m_wlast(m_wlast),
        .m_wvalid(m_wvalid),
        .m_wready(m_wready),
        .m_bid(m_bid),
        .m_bresp(m_bresp),
        .m_bvalid(m_bvalid),
        .m_bready(m_bready),
        .m_arid(m_arid),
        .m_araddr(m_araddr),
        .m_arlen(m_arlen),
        .m_arsize(m_arsize),
        .m_arburst(m_arburst),
        .m_arlock(m_arlock),
        .m_arcache(m_arcache),
        .m_arprot(m_arprot),
        .m_arqos(m_arqos),
        .m_arvalid(m_arvalid),
        .m_arready(m_arready),
        .m_rid(m_rid),
        .m_rdata(m_rdata),
        .m_rresp(m_rresp),
        .m_rlast(m_rlast),
        .m_rvalid(m_rvalid),
        .m_rready(m_rready));
wire [31:0] reads,bursts,writes;
cache_test_memory memory(.clk(clk),.reset(reset),.read_error_enable(1'b0),.write_error_enable(1'b0),.error_address(32'b0),
 .reads(reads),.bursts(bursts),.writes(writes),
        .s_awid(m_awid),
        .s_awaddr(m_awaddr),
        .s_awlen(m_awlen),
        .s_awsize(m_awsize),
        .s_awburst(m_awburst),
        .s_awlock(m_awlock),
        .s_awcache(m_awcache),
        .s_awprot(m_awprot),
        .s_awqos(m_awqos),
        .s_awvalid(m_awvalid),
        .s_awready(m_awready),
        .s_wdata(m_wdata),
        .s_wstrb(m_wstrb),
        .s_wlast(m_wlast),
        .s_wvalid(m_wvalid),
        .s_wready(m_wready),
        .s_bid(m_bid),
        .s_bresp(m_bresp),
        .s_bvalid(m_bvalid),
        .s_bready(m_bready),
        .s_arid(m_arid),
        .s_araddr(m_araddr),
        .s_arlen(m_arlen),
        .s_arsize(m_arsize),
        .s_arburst(m_arburst),
        .s_arlock(m_arlock),
        .s_arcache(m_arcache),
        .s_arprot(m_arprot),
        .s_arqos(m_arqos),
        .s_arvalid(m_arvalid),
        .s_arready(m_arready),
        .s_rid(m_rid),
        .s_rdata(m_rdata),
        .s_rresp(m_rresp),
        .s_rlast(m_rlast),
        .s_rvalid(m_rvalid),
        .s_rready(m_rready));
reg [31:0] rom[0:255];reg bv=0;reg [31:0] bd;
assign bqr=!reset && !bv;assign bsv=bv;assign bsd=bd;assign bse=0;
reg lv=0,le=0;reg [31:0] ld,result0=0,result1=0;
assign local_req_ready=!reset && !lv;assign local_rsp_valid=lv;
assign local_rsp_rdata=ld;assign local_rsp_error=le;
integer fence_count=0,commits=0,checks=0,k;
always @(posedge clk)begin
 if(reset)begin bv<=0;lv<=0;end
 else begin
  if(bv && bsr)bv<=0;
  if(bqv && bqr)begin bv<=1;bd<=rom[bqa[9:2]];end
  if(lv && local_rsp_ready)lv<=0;
  if(local_req_valid && local_req_ready)begin
   lv<=1;ld<=0;le<=0;
   if(local_req_write && local_req_addr==32'h00100000)result0<=local_req_wdata;
   else if(local_req_write && local_req_addr==32'h00100004)result1<=local_req_wdata;
   else le<=1;
  end
  if(fence_i)fence_count<=fence_count+1;
  if(commit_valid)commits<=commits+1;
 end
end
initial begin
 for(k=0;k<256;k=k+1)rom[k]=32'h00000013;
 for(k=0;k<8192;k=k+1)memory.memory[k]=0;
 rom[0]=32'h800000b7;rom[1]=32'h00008067;rom[8]=32'h00100073;
 memory.memory[0]=64'h800001b700700113;
 memory.memory[1]=64'h0021a02340018193;
 memory.memory[2]=64'h003202930001a203;
 memory.memory[3]=64'h0041a3030051a223;
 memory.memory[4]=64'h4133839302a003b7;
 memory.memory[5]=64'h10048493800004b7;
 memory.memory[6]=64'h0074a02300048567;
 memory.memory[7]=64'h7137071300900737;
 memory.memory[8]=64'h05078793800007b7;
 memory.memory[9]=64'h0000100f00e7a023;
 memory.memory[10]=64'h0004856700100713;
 memory.memory[11]=64'h0008288300a00837;
 memory.memory[12]=64'h8700293700082023;
 memory.memory[13]=64'h0139202305500993;
 memory.memory[14]=64'h00300a9300092a03;
 memory.memory[15]=64'h00082b0301582023;
 memory.memory[16]=64'h0085a023001005b7;
 memory.memory[17]=64'h0200069300e5a223;
 memory.memory[18]=64'h0000000000068067;
 memory.memory[32]=64'h0005006700100413;
 repeat(6)@(negedge clk);reset=0;
 wait(halted);@(negedge clk);
 if(fault!=5 || fault_pc!=32'h20)$fatal(1,"CPU did not return to BRAM EBREAK: fault=%d pc=%h",fault,fault_pc);
 if(result0!=42 || result1!=9)$fatal(1,"FENCE.I/self-modifying result mismatch: %d %d",result0,result1);
 if(fence_count!=1 || ih==0 || im<2 || dh==0 || bursts<3)$fatal(1,"Cache/FENCE coverage absent");
 if(cpu.u_regfile.regs[17]!=3 || cpu.u_regfile.regs[20]!=32'h55 || cpu.u_regfile.regs[22]!=3)$fatal(1,"Cache control/bypass failure");
 checks=10;
 $display("Checks: %0d Errors: 0; commits=%0d I hit/miss=%0d/%0d D hit/miss=%0d/%0d",checks,commits,ih,im,dh,dm);
 $display("RESULT: PASS");$finish;
end
initial begin #5000000;$fatal(1,"DDR CPU timeout");end
endmodule
