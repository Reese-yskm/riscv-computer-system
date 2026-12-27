// 硬件模块 | cache_axi_master.v | 将缓存行读写转换为 AXI 事务
// ============================================================
// Cache 内存端口转 AXI64：32 字节行读取用四拍 INCR，写直达为单拍。
// 所有 payload 在握手前保持；错误 refill 必须排空到 RLAST 才响应。
// 不在 MMIO 使用 burst，32 字节对齐的行不会跨 4 KiB。
// ============================================================
module cache_axi_master(input wire clk,reset,
    input wire req_valid,output wire req_ready,
    input wire [31:0] req_addr,input wire req_write,req_line,
    input wire [31:0] req_wdata,input wire [3:0] req_wstrb,
    output reg rsp_valid,input wire rsp_ready,
    output reg [255:0] rsp_line,output reg rsp_error,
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
    reg busy,writing,line_read,lane,aw_pending,w_pending,ar_pending,read_error;
    reg [31:0] address,data;reg [3:0] strobes;reg [2:0] beat;
    assign req_ready=!reset && !busy && !rsp_valid;
    assign m_awaddr=address;assign m_araddr=address;
    assign m_awvalid=!reset && aw_pending;assign m_wvalid=!reset && w_pending;
    assign m_arvalid=!reset && ar_pending;
    assign m_wdata=lane?{data,32'b0}:{32'b0,data};
    assign m_wstrb=lane?{strobes,4'b0}:{4'b0,strobes};assign m_wlast=1;
    assign m_bready=!reset && busy && writing && !aw_pending && !w_pending && !rsp_valid;
    assign m_rready=!reset && busy && !writing && !ar_pending && !rsp_valid;
    assign m_awid=0;assign m_arid=0;assign m_awlen=0;assign m_arlen=line_read?3:0;
    assign m_awsize=2;assign m_arsize=line_read?3:2;
    assign m_awburst=1;assign m_arburst=1;assign m_awlock=0;assign m_arlock=0;
    assign m_awcache=0;assign m_arcache=0;assign m_awprot=0;assign m_arprot=0;
    assign m_awqos=0;assign m_arqos=0;
    always @(posedge clk)begin
        if(reset)begin
            busy<=0;rsp_valid<=0;rsp_line<=0;rsp_error<=0;writing<=0;line_read<=0;
            lane<=0;aw_pending<=0;w_pending<=0;ar_pending<=0;address<=0;data<=0;
            strobes<=0;beat<=0;read_error<=0;
        end else begin
            if(req_valid && req_ready)begin
                busy<=1;writing<=req_write;line_read<=req_line;lane<=req_addr[2];
                address<=req_addr;data<=req_wdata;strobes<=req_wstrb;beat<=0;read_error<=0;
                aw_pending<=req_write;w_pending<=req_write;ar_pending<=!req_write;
                rsp_error<=0;rsp_line<=0;
            end
            if(m_awvalid && m_awready)aw_pending<=0;
            if(m_wvalid && m_wready)w_pending<=0;
            if(m_arvalid && m_arready)ar_pending<=0;
            if(m_bvalid && m_bready)begin rsp_valid<=1;rsp_error<=|m_bresp;end
            if(m_rvalid && m_rready)begin
                if(line_read)begin if(beat<4)rsp_line[beat*64+:64]<=m_rdata;end
                else rsp_line[31:0]<=lane?m_rdata[63:32]:m_rdata[31:0];
                if(|m_rresp)read_error<=1;
                if(m_rlast)begin
                    rsp_valid<=1;rsp_error<=read_error || (|m_rresp) || beat!=(line_read?3:0);
                end else if(beat<4)beat<=beat+1;
                else read_error<=1;
            end
            if(rsp_valid && rsp_ready)begin rsp_valid<=0;busy<=0;end
        end
    end
endmodule
