// 硬件模块 | axi_to_local.v | 将 AXI 访问转为本地总线请求
// ============================================================
// AXI4 单拍从接口转现有外设总线，保持原有 MMIO 地址及副作用。
// 分别缓存 AW/W，允许任意先后顺序；读写各通道不会重复执行。
// 本从接口只接 local_to_axi；不作为通用 burst 外设接口使用。
// ============================================================
module axi_to_local(input wire clk, reset,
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
    input wire s_rready,
    output wire req_valid, input wire req_ready,
    output wire [31:0] req_addr, output wire req_write,
    output wire [31:0] req_wdata, output wire [3:0] req_wstrb,
    input wire rsp_valid, output wire rsp_ready,
    input wire [31:0] rsp_rdata, input wire rsp_error
);
    reg have_aw,have_w,have_ar,waiting,issued_write;
    reg [31:0] awaddr,araddr; reg [63:0] wdata; reg [7:0] wstrb;
    reg awid,arid; reg bv,rv,bid_reg,rid_reg;
    reg [1:0] br,rr; reg [63:0] rd;
    wire write_available=have_aw && have_w;
    assign s_awready=!reset && !have_aw && !waiting && !bv && !rv;
    assign s_wready=!reset && !have_w && !waiting && !bv && !rv;
    assign s_arready=!reset && !have_ar && !waiting && !bv && !rv;
    assign req_valid=!reset && !waiting && !bv && !rv && (write_available || have_ar);
    assign req_write=write_available;
    assign req_addr=write_available?awaddr:araddr;
    assign req_wdata=awaddr[2]?wdata[63:32]:wdata[31:0];
    assign req_wstrb=awaddr[2]?wstrb[7:4]:wstrb[3:0];
    assign rsp_ready=!reset && waiting && !bv && !rv;
    assign s_bvalid=bv && !reset; assign s_bresp=br; assign s_bid=bid_reg;
    assign s_rvalid=rv && !reset; assign s_rdata=rd; assign s_rresp=rr;
    assign s_rid=rid_reg; assign s_rlast=1;
    always @(posedge clk) begin
        if(reset) begin
            have_aw<=0; have_w<=0; have_ar<=0; waiting<=0; issued_write<=0;
            bv<=0; rv<=0; br<=0; rr<=0; rd<=0; awaddr<=0; araddr<=0;
            wdata<=0; wstrb<=0; awid<=0; arid<=0; bid_reg<=0; rid_reg<=0;
        end else begin
            if(s_awvalid && s_awready) begin have_aw<=1; awaddr<=s_awaddr; awid<=s_awid; end
            if(s_wvalid && s_wready) begin have_w<=1; wdata<=s_wdata; wstrb<=s_wstrb; end
            if(s_arvalid && s_arready) begin have_ar<=1; araddr<=s_araddr; arid<=s_arid; end
            if(req_valid && req_ready) begin waiting<=1; issued_write<=req_write; end
            if(rsp_valid && rsp_ready) begin
                waiting<=0;
                if(issued_write) begin
                    have_aw<=0; have_w<=0; bv<=1; br<=rsp_error?2'b10:0; bid_reg<=awid;
                end else begin
                    have_ar<=0; rv<=1; rr<=rsp_error?2'b10:0; rid_reg<=arid;
                    rd<=araddr[2]?{rsp_rdata,32'b0}:{32'b0,rsp_rdata};
                end
            end
            if(bv && s_bready) bv<=0;
            if(rv && s_rready) rv<=0;
        end
    end
endmodule
