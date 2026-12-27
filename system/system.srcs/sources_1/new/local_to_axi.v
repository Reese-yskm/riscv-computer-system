// 硬件模块 | local_to_axi.v | 将本地访问转换为 AXI 请求
// ============================================================
// CPU 局部握手转 AXI4 Master：一次只允许一笔在途事务。
// 32 位访问保留字节地址，以地址 bit2 选择 64 位 AXI 数据通道。
// AW/W 独立握手；地址、数据及响应均保持到对端接收。
// 不产生 burst、不预取 MMIO；DDR 扫描器另有 burst 读主机。
// ============================================================
module local_to_axi(input wire clk, reset,
    input wire req_valid, output wire req_ready,
    input wire [31:0] req_addr, input wire req_write,
    input wire [31:0] req_wdata, input wire [3:0] req_wstrb,
    output reg rsp_valid, input wire rsp_ready,
    output reg [31:0] rsp_rdata, output reg rsp_error,
    output wire m_awid,
    output wire [31:0] m_awaddr,
    output wire [7:0] m_awlen,
    output wire [2:0] m_awsize,
    output wire [1:0] m_awburst,
    output wire m_awlock,
    output wire [3:0] m_awcache,
    output wire [2:0] m_awprot,
    output wire [3:0] m_awqos,
    output wire m_awvalid,
    input wire m_awready,
    output wire [63:0] m_wdata,
    output wire [7:0] m_wstrb,
    output wire m_wlast,
    output wire m_wvalid,
    input wire m_wready,
    input wire m_bid,
    input wire [1:0] m_bresp,
    input wire m_bvalid,
    output wire m_bready,
    output wire m_arid,
    output wire [31:0] m_araddr,
    output wire [7:0] m_arlen,
    output wire [2:0] m_arsize,
    output wire [1:0] m_arburst,
    output wire m_arlock,
    output wire [3:0] m_arcache,
    output wire [2:0] m_arprot,
    output wire [3:0] m_arqos,
    output wire m_arvalid,
    input wire m_arready,
    input wire m_rid,
    input wire [63:0] m_rdata,
    input wire [1:0] m_rresp,
    input wire m_rlast,
    input wire m_rvalid,
    output wire m_rready
);
    reg busy, writing, lane, aw_pending, w_pending, ar_pending;
    reg [31:0] address, data;
    reg [3:0] strobes;
    assign req_ready=!reset && !busy && !rsp_valid;
    assign m_awaddr=address; assign m_araddr=address;
    assign m_awvalid=!reset && aw_pending;
    assign m_wvalid=!reset && w_pending;
    assign m_arvalid=!reset && ar_pending;
    assign m_wdata=lane?{data,32'b0}:{32'b0,data};
    assign m_wstrb=lane?{strobes,4'b0}:{4'b0,strobes};
    assign m_wlast=1;
    assign m_bready=!reset && busy && writing && !aw_pending && !w_pending && !rsp_valid;
    assign m_rready=!reset && busy && !writing && !ar_pending && !rsp_valid;
    assign m_awid=0; assign m_arid=0;
    assign m_awlen=0; assign m_arlen=0;
    assign m_awsize=2; assign m_arsize=2;
    assign m_awburst=1; assign m_arburst=1;
    assign m_awlock=0; assign m_arlock=0;
    assign m_awcache=0; assign m_arcache=0;
    assign m_awprot=0; assign m_arprot=0;
    assign m_awqos=0; assign m_arqos=0;
    always @(posedge clk) begin
        if(reset) begin
            busy<=0; rsp_valid<=0; rsp_rdata<=0; rsp_error<=0;
            aw_pending<=0; w_pending<=0; ar_pending<=0;
            writing<=0; lane<=0; address<=0; data<=0; strobes<=0;
        end else begin
            if(req_valid && req_ready) begin
                busy<=1; writing<=req_write; lane<=req_addr[2];
                address<=req_addr; data<=req_wdata; strobes<=req_wstrb;
                aw_pending<=req_write; w_pending<=req_write; ar_pending<=!req_write;
            end
            if(m_awvalid && m_awready) aw_pending<=0;
            if(m_wvalid && m_wready) w_pending<=0;
            if(m_arvalid && m_arready) ar_pending<=0;
            if(m_bvalid && m_bready) begin
                rsp_valid<=1; rsp_rdata<=0; rsp_error<=|m_bresp;
            end
            if(m_rvalid && m_rready) begin
                rsp_valid<=1; rsp_rdata<=lane?m_rdata[63:32]:m_rdata[31:0];
                rsp_error<=(|m_rresp) || !m_rlast;
            end
            if(rsp_valid && rsp_ready) begin rsp_valid<=0; busy<=0; end
        end
    end
endmodule
