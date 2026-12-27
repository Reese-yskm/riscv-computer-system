// 硬件模块 | soc_axi_bridge.v | 桥接 CPU 与 AXI 外设
// ============================================================
// 现有 CPU/加载器经 AXI 访问外设，DDR 窗口送入 MIG 互连。
// 取指由独立路由管理；本模块处理外设及不可缓存 DDR 数据访问。
// 地址路由在请求接收时锁存，不随 DDR ready 的后续变化切换。
// ============================================================
module soc_axi_bridge(input wire clk,reset,ddr_ready,
    input wire req_valid, output wire req_ready,
    input wire [31:0] req_addr, input wire req_write,
    input wire [31:0] req_wdata, input wire [3:0] req_wstrb,
    output wire rsp_valid, input wire rsp_ready,
    output wire [31:0] rsp_rdata, output wire rsp_error,
    output wire ddr_awid,
    output wire [31:0] ddr_awaddr,
    output wire [7:0] ddr_awlen,
    output wire [2:0] ddr_awsize,
    output wire [1:0] ddr_awburst,
    output wire ddr_awlock,
    output wire [3:0] ddr_awcache,
    output wire [2:0] ddr_awprot,
    output wire [3:0] ddr_awqos,
    output wire ddr_awvalid,
    input wire ddr_awready,
    output wire [63:0] ddr_wdata,
    output wire [7:0] ddr_wstrb,
    output wire ddr_wlast,
    output wire ddr_wvalid,
    input wire ddr_wready,
    input wire ddr_bid,
    input wire [1:0] ddr_bresp,
    input wire ddr_bvalid,
    output wire ddr_bready,
    output wire ddr_arid,
    output wire [31:0] ddr_araddr,
    output wire [7:0] ddr_arlen,
    output wire [2:0] ddr_arsize,
    output wire [1:0] ddr_arburst,
    output wire ddr_arlock,
    output wire [3:0] ddr_arcache,
    output wire [2:0] ddr_arprot,
    output wire [3:0] ddr_arqos,
    output wire ddr_arvalid,
    input wire ddr_arready,
    input wire ddr_rid,
    input wire [63:0] ddr_rdata,
    input wire [1:0] ddr_rresp,
    input wire ddr_rlast,
    input wire ddr_rvalid,
    output wire ddr_rready,
    output wire local_req_valid, input wire local_req_ready,
    output wire [31:0] local_req_addr, output wire local_req_write,
    output wire [31:0] local_req_wdata, output wire [3:0] local_req_wstrb,
    input wire local_rsp_valid, output wire local_rsp_ready,
    input wire [31:0] local_rsp_rdata, input wire local_rsp_error
);
    wire cpu_awid;
    wire [31:0] cpu_awaddr;
    wire [7:0] cpu_awlen;
    wire [2:0] cpu_awsize;
    wire [1:0] cpu_awburst;
    wire cpu_awlock;
    wire [3:0] cpu_awcache;
    wire [2:0] cpu_awprot;
    wire [3:0] cpu_awqos;
    wire cpu_awvalid;
    wire cpu_awready;
    wire [63:0] cpu_wdata;
    wire [7:0] cpu_wstrb;
    wire cpu_wlast;
    wire cpu_wvalid;
    wire cpu_wready;
    wire cpu_bid;
    wire [1:0] cpu_bresp;
    wire cpu_bvalid;
    wire cpu_bready;
    wire cpu_arid;
    wire [31:0] cpu_araddr;
    wire [7:0] cpu_arlen;
    wire [2:0] cpu_arsize;
    wire [1:0] cpu_arburst;
    wire cpu_arlock;
    wire [3:0] cpu_arcache;
    wire [2:0] cpu_arprot;
    wire [3:0] cpu_arqos;
    wire cpu_arvalid;
    wire cpu_arready;
    wire cpu_rid;
    wire [63:0] cpu_rdata;
    wire [1:0] cpu_rresp;
    wire cpu_rlast;
    wire cpu_rvalid;
    wire cpu_rready;
    wire dev_awid;
    wire [31:0] dev_awaddr;
    wire [7:0] dev_awlen;
    wire [2:0] dev_awsize;
    wire [1:0] dev_awburst;
    wire dev_awlock;
    wire [3:0] dev_awcache;
    wire [2:0] dev_awprot;
    wire [3:0] dev_awqos;
    wire dev_awvalid;
    wire dev_awready;
    wire [63:0] dev_wdata;
    wire [7:0] dev_wstrb;
    wire dev_wlast;
    wire dev_wvalid;
    wire dev_wready;
    wire dev_bid;
    wire [1:0] dev_bresp;
    wire dev_bvalid;
    wire dev_bready;
    wire dev_arid;
    wire [31:0] dev_araddr;
    wire [7:0] dev_arlen;
    wire [2:0] dev_arsize;
    wire [1:0] dev_arburst;
    wire dev_arlock;
    wire [3:0] dev_arcache;
    wire [2:0] dev_arprot;
    wire [3:0] dev_arqos;
    wire dev_arvalid;
    wire dev_arready;
    wire dev_rid;
    wire [63:0] dev_rdata;
    wire [1:0] dev_rresp;
    wire dev_rlast;
    wire dev_rvalid;
    wire dev_rready;
    reg route_ddr;
    always @(posedge clk) begin
        if(reset) route_ddr<=0;
        else if(req_valid && req_ready)
            route_ddr<=ddr_ready && req_addr>=32'h80000000 && req_addr<32'h88000000;
    end
    local_to_axi master(.clk(clk),.reset(reset),
        .req_valid(req_valid),.req_ready(req_ready),.req_addr(req_addr),
        .req_write(req_write),.req_wdata(req_wdata),.req_wstrb(req_wstrb),
        .rsp_valid(rsp_valid),.rsp_ready(rsp_ready),.rsp_rdata(rsp_rdata),.rsp_error(rsp_error),
        .m_awid(cpu_awid),
        .m_awaddr(cpu_awaddr),
        .m_awlen(cpu_awlen),
        .m_awsize(cpu_awsize),
        .m_awburst(cpu_awburst),
        .m_awlock(cpu_awlock),
        .m_awcache(cpu_awcache),
        .m_awprot(cpu_awprot),
        .m_awqos(cpu_awqos),
        .m_awvalid(cpu_awvalid),
        .m_awready(cpu_awready),
        .m_wdata(cpu_wdata),
        .m_wstrb(cpu_wstrb),
        .m_wlast(cpu_wlast),
        .m_wvalid(cpu_wvalid),
        .m_wready(cpu_wready),
        .m_bid(cpu_bid),
        .m_bresp(cpu_bresp),
        .m_bvalid(cpu_bvalid),
        .m_bready(cpu_bready),
        .m_arid(cpu_arid),
        .m_araddr(cpu_araddr),
        .m_arlen(cpu_arlen),
        .m_arsize(cpu_arsize),
        .m_arburst(cpu_arburst),
        .m_arlock(cpu_arlock),
        .m_arcache(cpu_arcache),
        .m_arprot(cpu_arprot),
        .m_arqos(cpu_arqos),
        .m_arvalid(cpu_arvalid),
        .m_arready(cpu_arready),
        .m_rid(cpu_rid),
        .m_rdata(cpu_rdata),
        .m_rresp(cpu_rresp),
        .m_rlast(cpu_rlast),
        .m_rvalid(cpu_rvalid),
        .m_rready(cpu_rready));
    axi_to_local peripherals(.clk(clk),.reset(reset),
        .s_awid(dev_awid),
        .s_awaddr(dev_awaddr),
        .s_awlen(dev_awlen),
        .s_awsize(dev_awsize),
        .s_awburst(dev_awburst),
        .s_awlock(dev_awlock),
        .s_awcache(dev_awcache),
        .s_awprot(dev_awprot),
        .s_awqos(dev_awqos),
        .s_awvalid(dev_awvalid),
        .s_awready(dev_awready),
        .s_wdata(dev_wdata),
        .s_wstrb(dev_wstrb),
        .s_wlast(dev_wlast),
        .s_wvalid(dev_wvalid),
        .s_wready(dev_wready),
        .s_bid(dev_bid),
        .s_bresp(dev_bresp),
        .s_bvalid(dev_bvalid),
        .s_bready(dev_bready),
        .s_arid(dev_arid),
        .s_araddr(dev_araddr),
        .s_arlen(dev_arlen),
        .s_arsize(dev_arsize),
        .s_arburst(dev_arburst),
        .s_arlock(dev_arlock),
        .s_arcache(dev_arcache),
        .s_arprot(dev_arprot),
        .s_arqos(dev_arqos),
        .s_arvalid(dev_arvalid),
        .s_arready(dev_arready),
        .s_rid(dev_rid),
        .s_rdata(dev_rdata),
        .s_rresp(dev_rresp),
        .s_rlast(dev_rlast),
        .s_rvalid(dev_rvalid),
        .s_rready(dev_rready),
        .req_valid(local_req_valid),.req_ready(local_req_ready),.req_addr(local_req_addr),
        .req_write(local_req_write),.req_wdata(local_req_wdata),.req_wstrb(local_req_wstrb),
        .rsp_valid(local_rsp_valid),.rsp_ready(local_rsp_ready),
        .rsp_rdata(local_rsp_rdata),.rsp_error(local_rsp_error));
    assign ddr_awid=cpu_awid;
    assign dev_awid=cpu_awid;
    assign ddr_awaddr=cpu_awaddr;
    assign dev_awaddr=cpu_awaddr;
    assign ddr_awlen=cpu_awlen;
    assign dev_awlen=cpu_awlen;
    assign ddr_awsize=cpu_awsize;
    assign dev_awsize=cpu_awsize;
    assign ddr_awburst=cpu_awburst;
    assign dev_awburst=cpu_awburst;
    assign ddr_awlock=cpu_awlock;
    assign dev_awlock=cpu_awlock;
    assign ddr_awcache=cpu_awcache;
    assign dev_awcache=cpu_awcache;
    assign ddr_awprot=cpu_awprot;
    assign dev_awprot=cpu_awprot;
    assign ddr_awqos=cpu_awqos;
    assign dev_awqos=cpu_awqos;
    assign ddr_awvalid=cpu_awvalid && route_ddr;
    assign dev_awvalid=cpu_awvalid && !route_ddr;
    assign cpu_awready=route_ddr?ddr_awready:dev_awready;
    assign ddr_wdata=cpu_wdata;
    assign dev_wdata=cpu_wdata;
    assign ddr_wstrb=cpu_wstrb;
    assign dev_wstrb=cpu_wstrb;
    assign ddr_wlast=cpu_wlast;
    assign dev_wlast=cpu_wlast;
    assign ddr_wvalid=cpu_wvalid && route_ddr;
    assign dev_wvalid=cpu_wvalid && !route_ddr;
    assign cpu_wready=route_ddr?ddr_wready:dev_wready;
    assign cpu_bid=route_ddr?ddr_bid:dev_bid;
    assign cpu_bresp=route_ddr?ddr_bresp:dev_bresp;
    assign cpu_bvalid=route_ddr?ddr_bvalid:dev_bvalid;
    assign ddr_bready=cpu_bready && route_ddr;
    assign dev_bready=cpu_bready && !route_ddr;
    assign ddr_arid=cpu_arid;
    assign dev_arid=cpu_arid;
    assign ddr_araddr=cpu_araddr;
    assign dev_araddr=cpu_araddr;
    assign ddr_arlen=cpu_arlen;
    assign dev_arlen=cpu_arlen;
    assign ddr_arsize=cpu_arsize;
    assign dev_arsize=cpu_arsize;
    assign ddr_arburst=cpu_arburst;
    assign dev_arburst=cpu_arburst;
    assign ddr_arlock=cpu_arlock;
    assign dev_arlock=cpu_arlock;
    assign ddr_arcache=cpu_arcache;
    assign dev_arcache=cpu_arcache;
    assign ddr_arprot=cpu_arprot;
    assign dev_arprot=cpu_arprot;
    assign ddr_arqos=cpu_arqos;
    assign dev_arqos=cpu_arqos;
    assign ddr_arvalid=cpu_arvalid && route_ddr;
    assign dev_arvalid=cpu_arvalid && !route_ddr;
    assign cpu_arready=route_ddr?ddr_arready:dev_arready;
    assign cpu_rid=route_ddr?ddr_rid:dev_rid;
    assign cpu_rdata=route_ddr?ddr_rdata:dev_rdata;
    assign cpu_rresp=route_ddr?ddr_rresp:dev_rresp;
    assign cpu_rlast=route_ddr?ddr_rlast:dev_rlast;
    assign cpu_rvalid=route_ddr?ddr_rvalid:dev_rvalid;
    assign ddr_rready=cpu_rready && route_ddr;
    assign dev_rready=cpu_rready && !route_ddr;
endmodule
