//Copyright 1986-2020 Xilinx, Inc. All Rights Reserved.
//--------------------------------------------------------------------------------
//Tool Version: Vivado v.2020.2 (win64) Build 3064766 Wed Nov 18 09:12:45 MST 2020
//Date        : Fri Dec 11 20:08:46 2026
//Host        : LAPTOP-UB82EOJA running 64-bit major release  (build 9200)
//Command     : generate_target ddr_fabric_wrapper.bd
//Design      : ddr_fabric_wrapper
//Purpose     : IP block netlist
//--------------------------------------------------------------------------------
`timescale 1 ps / 1 ps

module ddr_fabric_wrapper
   (CPU_AXI_araddr,
    CPU_AXI_arburst,
    CPU_AXI_arcache,
    CPU_AXI_arid,
    CPU_AXI_arlen,
    CPU_AXI_arlock,
    CPU_AXI_arprot,
    CPU_AXI_arqos,
    CPU_AXI_arready,
    CPU_AXI_arregion,
    CPU_AXI_arsize,
    CPU_AXI_arvalid,
    CPU_AXI_awaddr,
    CPU_AXI_awburst,
    CPU_AXI_awcache,
    CPU_AXI_awid,
    CPU_AXI_awlen,
    CPU_AXI_awlock,
    CPU_AXI_awprot,
    CPU_AXI_awqos,
    CPU_AXI_awready,
    CPU_AXI_awregion,
    CPU_AXI_awsize,
    CPU_AXI_awvalid,
    CPU_AXI_bid,
    CPU_AXI_bready,
    CPU_AXI_bresp,
    CPU_AXI_bvalid,
    CPU_AXI_rdata,
    CPU_AXI_rid,
    CPU_AXI_rlast,
    CPU_AXI_rready,
    CPU_AXI_rresp,
    CPU_AXI_rvalid,
    CPU_AXI_wdata,
    CPU_AXI_wlast,
    CPU_AXI_wready,
    CPU_AXI_wstrb,
    CPU_AXI_wvalid,
    DDR2_0_addr,
    DDR2_0_ba,
    DDR2_0_cas_n,
    DDR2_0_ck_n,
    DDR2_0_ck_p,
    DDR2_0_cke,
    DDR2_0_cs_n,
    DDR2_0_dm,
    DDR2_0_dq,
    DDR2_0_dqs_n,
    DDR2_0_dqs_p,
    DDR2_0_odt,
    DDR2_0_ras_n,
    DDR2_0_we_n,
    SCAN_AXI_araddr,
    SCAN_AXI_arburst,
    SCAN_AXI_arcache,
    SCAN_AXI_arid,
    SCAN_AXI_arlen,
    SCAN_AXI_arlock,
    SCAN_AXI_arprot,
    SCAN_AXI_arqos,
    SCAN_AXI_arready,
    SCAN_AXI_arregion,
    SCAN_AXI_arsize,
    SCAN_AXI_arvalid,
    SCAN_AXI_awaddr,
    SCAN_AXI_awburst,
    SCAN_AXI_awcache,
    SCAN_AXI_awid,
    SCAN_AXI_awlen,
    SCAN_AXI_awlock,
    SCAN_AXI_awprot,
    SCAN_AXI_awqos,
    SCAN_AXI_awready,
    SCAN_AXI_awregion,
    SCAN_AXI_awsize,
    SCAN_AXI_awvalid,
    SCAN_AXI_bid,
    SCAN_AXI_bready,
    SCAN_AXI_bresp,
    SCAN_AXI_bvalid,
    SCAN_AXI_rdata,
    SCAN_AXI_rid,
    SCAN_AXI_rlast,
    SCAN_AXI_rready,
    SCAN_AXI_rresp,
    SCAN_AXI_rvalid,
    SCAN_AXI_wdata,
    SCAN_AXI_wlast,
    SCAN_AXI_wready,
    SCAN_AXI_wstrb,
    SCAN_AXI_wvalid,
    cpu_clk,
    cpu_resetn,
    ready,
    ref_clk,
    resetn,
    scan_clk,
    scan_resetn);
  input [31:0]CPU_AXI_araddr;
  input [1:0]CPU_AXI_arburst;
  input [3:0]CPU_AXI_arcache;
  input [3:0]CPU_AXI_arid;
  input [7:0]CPU_AXI_arlen;
  input [0:0]CPU_AXI_arlock;
  input [2:0]CPU_AXI_arprot;
  input [3:0]CPU_AXI_arqos;
  output CPU_AXI_arready;
  input [3:0]CPU_AXI_arregion;
  input [2:0]CPU_AXI_arsize;
  input CPU_AXI_arvalid;
  input [31:0]CPU_AXI_awaddr;
  input [1:0]CPU_AXI_awburst;
  input [3:0]CPU_AXI_awcache;
  input [3:0]CPU_AXI_awid;
  input [7:0]CPU_AXI_awlen;
  input [0:0]CPU_AXI_awlock;
  input [2:0]CPU_AXI_awprot;
  input [3:0]CPU_AXI_awqos;
  output CPU_AXI_awready;
  input [3:0]CPU_AXI_awregion;
  input [2:0]CPU_AXI_awsize;
  input CPU_AXI_awvalid;
  output [3:0]CPU_AXI_bid;
  input CPU_AXI_bready;
  output [1:0]CPU_AXI_bresp;
  output CPU_AXI_bvalid;
  output [63:0]CPU_AXI_rdata;
  output [3:0]CPU_AXI_rid;
  output CPU_AXI_rlast;
  input CPU_AXI_rready;
  output [1:0]CPU_AXI_rresp;
  output CPU_AXI_rvalid;
  input [63:0]CPU_AXI_wdata;
  input CPU_AXI_wlast;
  output CPU_AXI_wready;
  input [7:0]CPU_AXI_wstrb;
  input CPU_AXI_wvalid;
  output [12:0]DDR2_0_addr;
  output [2:0]DDR2_0_ba;
  output DDR2_0_cas_n;
  output [0:0]DDR2_0_ck_n;
  output [0:0]DDR2_0_ck_p;
  output [0:0]DDR2_0_cke;
  output [0:0]DDR2_0_cs_n;
  output [1:0]DDR2_0_dm;
  inout [15:0]DDR2_0_dq;
  inout [1:0]DDR2_0_dqs_n;
  inout [1:0]DDR2_0_dqs_p;
  output [0:0]DDR2_0_odt;
  output DDR2_0_ras_n;
  output DDR2_0_we_n;
  input [31:0]SCAN_AXI_araddr;
  input [1:0]SCAN_AXI_arburst;
  input [3:0]SCAN_AXI_arcache;
  input [3:0]SCAN_AXI_arid;
  input [7:0]SCAN_AXI_arlen;
  input [0:0]SCAN_AXI_arlock;
  input [2:0]SCAN_AXI_arprot;
  input [3:0]SCAN_AXI_arqos;
  output SCAN_AXI_arready;
  input [3:0]SCAN_AXI_arregion;
  input [2:0]SCAN_AXI_arsize;
  input SCAN_AXI_arvalid;
  input [31:0]SCAN_AXI_awaddr;
  input [1:0]SCAN_AXI_awburst;
  input [3:0]SCAN_AXI_awcache;
  input [3:0]SCAN_AXI_awid;
  input [7:0]SCAN_AXI_awlen;
  input [0:0]SCAN_AXI_awlock;
  input [2:0]SCAN_AXI_awprot;
  input [3:0]SCAN_AXI_awqos;
  output SCAN_AXI_awready;
  input [3:0]SCAN_AXI_awregion;
  input [2:0]SCAN_AXI_awsize;
  input SCAN_AXI_awvalid;
  output [3:0]SCAN_AXI_bid;
  input SCAN_AXI_bready;
  output [1:0]SCAN_AXI_bresp;
  output SCAN_AXI_bvalid;
  output [63:0]SCAN_AXI_rdata;
  output [3:0]SCAN_AXI_rid;
  output SCAN_AXI_rlast;
  input SCAN_AXI_rready;
  output [1:0]SCAN_AXI_rresp;
  output SCAN_AXI_rvalid;
  input [63:0]SCAN_AXI_wdata;
  input SCAN_AXI_wlast;
  output SCAN_AXI_wready;
  input [7:0]SCAN_AXI_wstrb;
  input SCAN_AXI_wvalid;
  input cpu_clk;
  input cpu_resetn;
  output ready;
  input ref_clk;
  input resetn;
  input scan_clk;
  input scan_resetn;

  wire [31:0]CPU_AXI_araddr;
  wire [1:0]CPU_AXI_arburst;
  wire [3:0]CPU_AXI_arcache;
  wire [3:0]CPU_AXI_arid;
  wire [7:0]CPU_AXI_arlen;
  wire [0:0]CPU_AXI_arlock;
  wire [2:0]CPU_AXI_arprot;
  wire [3:0]CPU_AXI_arqos;
  wire CPU_AXI_arready;
  wire [3:0]CPU_AXI_arregion;
  wire [2:0]CPU_AXI_arsize;
  wire CPU_AXI_arvalid;
  wire [31:0]CPU_AXI_awaddr;
  wire [1:0]CPU_AXI_awburst;
  wire [3:0]CPU_AXI_awcache;
  wire [3:0]CPU_AXI_awid;
  wire [7:0]CPU_AXI_awlen;
  wire [0:0]CPU_AXI_awlock;
  wire [2:0]CPU_AXI_awprot;
  wire [3:0]CPU_AXI_awqos;
  wire CPU_AXI_awready;
  wire [3:0]CPU_AXI_awregion;
  wire [2:0]CPU_AXI_awsize;
  wire CPU_AXI_awvalid;
  wire [3:0]CPU_AXI_bid;
  wire CPU_AXI_bready;
  wire [1:0]CPU_AXI_bresp;
  wire CPU_AXI_bvalid;
  wire [63:0]CPU_AXI_rdata;
  wire [3:0]CPU_AXI_rid;
  wire CPU_AXI_rlast;
  wire CPU_AXI_rready;
  wire [1:0]CPU_AXI_rresp;
  wire CPU_AXI_rvalid;
  wire [63:0]CPU_AXI_wdata;
  wire CPU_AXI_wlast;
  wire CPU_AXI_wready;
  wire [7:0]CPU_AXI_wstrb;
  wire CPU_AXI_wvalid;
  wire [12:0]DDR2_0_addr;
  wire [2:0]DDR2_0_ba;
  wire DDR2_0_cas_n;
  wire [0:0]DDR2_0_ck_n;
  wire [0:0]DDR2_0_ck_p;
  wire [0:0]DDR2_0_cke;
  wire [0:0]DDR2_0_cs_n;
  wire [1:0]DDR2_0_dm;
  wire [15:0]DDR2_0_dq;
  wire [1:0]DDR2_0_dqs_n;
  wire [1:0]DDR2_0_dqs_p;
  wire [0:0]DDR2_0_odt;
  wire DDR2_0_ras_n;
  wire DDR2_0_we_n;
  wire [31:0]SCAN_AXI_araddr;
  wire [1:0]SCAN_AXI_arburst;
  wire [3:0]SCAN_AXI_arcache;
  wire [3:0]SCAN_AXI_arid;
  wire [7:0]SCAN_AXI_arlen;
  wire [0:0]SCAN_AXI_arlock;
  wire [2:0]SCAN_AXI_arprot;
  wire [3:0]SCAN_AXI_arqos;
  wire SCAN_AXI_arready;
  wire [3:0]SCAN_AXI_arregion;
  wire [2:0]SCAN_AXI_arsize;
  wire SCAN_AXI_arvalid;
  wire [31:0]SCAN_AXI_awaddr;
  wire [1:0]SCAN_AXI_awburst;
  wire [3:0]SCAN_AXI_awcache;
  wire [3:0]SCAN_AXI_awid;
  wire [7:0]SCAN_AXI_awlen;
  wire [0:0]SCAN_AXI_awlock;
  wire [2:0]SCAN_AXI_awprot;
  wire [3:0]SCAN_AXI_awqos;
  wire SCAN_AXI_awready;
  wire [3:0]SCAN_AXI_awregion;
  wire [2:0]SCAN_AXI_awsize;
  wire SCAN_AXI_awvalid;
  wire [3:0]SCAN_AXI_bid;
  wire SCAN_AXI_bready;
  wire [1:0]SCAN_AXI_bresp;
  wire SCAN_AXI_bvalid;
  wire [63:0]SCAN_AXI_rdata;
  wire [3:0]SCAN_AXI_rid;
  wire SCAN_AXI_rlast;
  wire SCAN_AXI_rready;
  wire [1:0]SCAN_AXI_rresp;
  wire SCAN_AXI_rvalid;
  wire [63:0]SCAN_AXI_wdata;
  wire SCAN_AXI_wlast;
  wire SCAN_AXI_wready;
  wire [7:0]SCAN_AXI_wstrb;
  wire SCAN_AXI_wvalid;
  wire cpu_clk;
  wire cpu_resetn;
  wire ready;
  wire ref_clk;
  wire resetn;
  wire scan_clk;
  wire scan_resetn;

  ddr_fabric ddr_fabric_i
       (.CPU_AXI_araddr(CPU_AXI_araddr),
        .CPU_AXI_arburst(CPU_AXI_arburst),
        .CPU_AXI_arcache(CPU_AXI_arcache),
        .CPU_AXI_arid(CPU_AXI_arid),
        .CPU_AXI_arlen(CPU_AXI_arlen),
        .CPU_AXI_arlock(CPU_AXI_arlock),
        .CPU_AXI_arprot(CPU_AXI_arprot),
        .CPU_AXI_arqos(CPU_AXI_arqos),
        .CPU_AXI_arready(CPU_AXI_arready),
        .CPU_AXI_arregion(CPU_AXI_arregion),
        .CPU_AXI_arsize(CPU_AXI_arsize),
        .CPU_AXI_arvalid(CPU_AXI_arvalid),
        .CPU_AXI_awaddr(CPU_AXI_awaddr),
        .CPU_AXI_awburst(CPU_AXI_awburst),
        .CPU_AXI_awcache(CPU_AXI_awcache),
        .CPU_AXI_awid(CPU_AXI_awid),
        .CPU_AXI_awlen(CPU_AXI_awlen),
        .CPU_AXI_awlock(CPU_AXI_awlock),
        .CPU_AXI_awprot(CPU_AXI_awprot),
        .CPU_AXI_awqos(CPU_AXI_awqos),
        .CPU_AXI_awready(CPU_AXI_awready),
        .CPU_AXI_awregion(CPU_AXI_awregion),
        .CPU_AXI_awsize(CPU_AXI_awsize),
        .CPU_AXI_awvalid(CPU_AXI_awvalid),
        .CPU_AXI_bid(CPU_AXI_bid),
        .CPU_AXI_bready(CPU_AXI_bready),
        .CPU_AXI_bresp(CPU_AXI_bresp),
        .CPU_AXI_bvalid(CPU_AXI_bvalid),
        .CPU_AXI_rdata(CPU_AXI_rdata),
        .CPU_AXI_rid(CPU_AXI_rid),
        .CPU_AXI_rlast(CPU_AXI_rlast),
        .CPU_AXI_rready(CPU_AXI_rready),
        .CPU_AXI_rresp(CPU_AXI_rresp),
        .CPU_AXI_rvalid(CPU_AXI_rvalid),
        .CPU_AXI_wdata(CPU_AXI_wdata),
        .CPU_AXI_wlast(CPU_AXI_wlast),
        .CPU_AXI_wready(CPU_AXI_wready),
        .CPU_AXI_wstrb(CPU_AXI_wstrb),
        .CPU_AXI_wvalid(CPU_AXI_wvalid),
        .DDR2_0_addr(DDR2_0_addr),
        .DDR2_0_ba(DDR2_0_ba),
        .DDR2_0_cas_n(DDR2_0_cas_n),
        .DDR2_0_ck_n(DDR2_0_ck_n),
        .DDR2_0_ck_p(DDR2_0_ck_p),
        .DDR2_0_cke(DDR2_0_cke),
        .DDR2_0_cs_n(DDR2_0_cs_n),
        .DDR2_0_dm(DDR2_0_dm),
        .DDR2_0_dq(DDR2_0_dq),
        .DDR2_0_dqs_n(DDR2_0_dqs_n),
        .DDR2_0_dqs_p(DDR2_0_dqs_p),
        .DDR2_0_odt(DDR2_0_odt),
        .DDR2_0_ras_n(DDR2_0_ras_n),
        .DDR2_0_we_n(DDR2_0_we_n),
        .SCAN_AXI_araddr(SCAN_AXI_araddr),
        .SCAN_AXI_arburst(SCAN_AXI_arburst),
        .SCAN_AXI_arcache(SCAN_AXI_arcache),
        .SCAN_AXI_arid(SCAN_AXI_arid),
        .SCAN_AXI_arlen(SCAN_AXI_arlen),
        .SCAN_AXI_arlock(SCAN_AXI_arlock),
        .SCAN_AXI_arprot(SCAN_AXI_arprot),
        .SCAN_AXI_arqos(SCAN_AXI_arqos),
        .SCAN_AXI_arready(SCAN_AXI_arready),
        .SCAN_AXI_arregion(SCAN_AXI_arregion),
        .SCAN_AXI_arsize(SCAN_AXI_arsize),
        .SCAN_AXI_arvalid(SCAN_AXI_arvalid),
        .SCAN_AXI_awaddr(SCAN_AXI_awaddr),
        .SCAN_AXI_awburst(SCAN_AXI_awburst),
        .SCAN_AXI_awcache(SCAN_AXI_awcache),
        .SCAN_AXI_awid(SCAN_AXI_awid),
        .SCAN_AXI_awlen(SCAN_AXI_awlen),
        .SCAN_AXI_awlock(SCAN_AXI_awlock),
        .SCAN_AXI_awprot(SCAN_AXI_awprot),
        .SCAN_AXI_awqos(SCAN_AXI_awqos),
        .SCAN_AXI_awready(SCAN_AXI_awready),
        .SCAN_AXI_awregion(SCAN_AXI_awregion),
        .SCAN_AXI_awsize(SCAN_AXI_awsize),
        .SCAN_AXI_awvalid(SCAN_AXI_awvalid),
        .SCAN_AXI_bid(SCAN_AXI_bid),
        .SCAN_AXI_bready(SCAN_AXI_bready),
        .SCAN_AXI_bresp(SCAN_AXI_bresp),
        .SCAN_AXI_bvalid(SCAN_AXI_bvalid),
        .SCAN_AXI_rdata(SCAN_AXI_rdata),
        .SCAN_AXI_rid(SCAN_AXI_rid),
        .SCAN_AXI_rlast(SCAN_AXI_rlast),
        .SCAN_AXI_rready(SCAN_AXI_rready),
        .SCAN_AXI_rresp(SCAN_AXI_rresp),
        .SCAN_AXI_rvalid(SCAN_AXI_rvalid),
        .SCAN_AXI_wdata(SCAN_AXI_wdata),
        .SCAN_AXI_wlast(SCAN_AXI_wlast),
        .SCAN_AXI_wready(SCAN_AXI_wready),
        .SCAN_AXI_wstrb(SCAN_AXI_wstrb),
        .SCAN_AXI_wvalid(SCAN_AXI_wvalid),
        .cpu_clk(cpu_clk),
        .cpu_resetn(cpu_resetn),
        .ready(ready),
        .ref_clk(ref_clk),
        .resetn(resetn),
        .scan_clk(scan_clk),
        .scan_resetn(scan_resetn));
endmodule
