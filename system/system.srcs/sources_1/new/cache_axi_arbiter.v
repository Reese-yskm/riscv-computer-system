// 硬件模块 | cache_axi_arbiter.v | 仲裁缓存与直通请求
// ============================================================
// DDR 三主机仲裁：原未缓存路径、D-Cache、I-Cache。
// 整笔锁定到 B/RLAST；轮转选择，防止取指长期压住数据访问。
// 各主机最多一笔在途并只用 ID=0，不依赖 ID 进行跨主机路由。
// ============================================================
module cache_axi_arbiter(input wire clk,reset,
    input wire s0_awid,
    input wire [31:0] s0_awaddr,
    input wire [7:0] s0_awlen,
    input wire [2:0] s0_awsize,
    input wire [1:0] s0_awburst,
    input wire s0_awlock,
    input wire [3:0] s0_awcache,
    input wire [2:0] s0_awprot,
    input wire [3:0] s0_awqos,
    input wire s0_awvalid,
    output wire s0_awready,
    input wire [63:0] s0_wdata,
    input wire [7:0] s0_wstrb,
    input wire s0_wlast,
    input wire s0_wvalid,
    output wire s0_wready,
    output wire s0_bid,
    output wire [1:0] s0_bresp,
    output wire s0_bvalid,
    input wire s0_bready,
    input wire s0_arid,
    input wire [31:0] s0_araddr,
    input wire [7:0] s0_arlen,
    input wire [2:0] s0_arsize,
    input wire [1:0] s0_arburst,
    input wire s0_arlock,
    input wire [3:0] s0_arcache,
    input wire [2:0] s0_arprot,
    input wire [3:0] s0_arqos,
    input wire s0_arvalid,
    output wire s0_arready,
    output wire s0_rid,
    output wire [63:0] s0_rdata,
    output wire [1:0] s0_rresp,
    output wire s0_rlast,
    output wire s0_rvalid,
    input wire s0_rready,
    input wire s1_awid,
    input wire [31:0] s1_awaddr,
    input wire [7:0] s1_awlen,
    input wire [2:0] s1_awsize,
    input wire [1:0] s1_awburst,
    input wire s1_awlock,
    input wire [3:0] s1_awcache,
    input wire [2:0] s1_awprot,
    input wire [3:0] s1_awqos,
    input wire s1_awvalid,
    output wire s1_awready,
    input wire [63:0] s1_wdata,
    input wire [7:0] s1_wstrb,
    input wire s1_wlast,
    input wire s1_wvalid,
    output wire s1_wready,
    output wire s1_bid,
    output wire [1:0] s1_bresp,
    output wire s1_bvalid,
    input wire s1_bready,
    input wire s1_arid,
    input wire [31:0] s1_araddr,
    input wire [7:0] s1_arlen,
    input wire [2:0] s1_arsize,
    input wire [1:0] s1_arburst,
    input wire s1_arlock,
    input wire [3:0] s1_arcache,
    input wire [2:0] s1_arprot,
    input wire [3:0] s1_arqos,
    input wire s1_arvalid,
    output wire s1_arready,
    output wire s1_rid,
    output wire [63:0] s1_rdata,
    output wire [1:0] s1_rresp,
    output wire s1_rlast,
    output wire s1_rvalid,
    input wire s1_rready,
    input wire s2_awid,
    input wire [31:0] s2_awaddr,
    input wire [7:0] s2_awlen,
    input wire [2:0] s2_awsize,
    input wire [1:0] s2_awburst,
    input wire s2_awlock,
    input wire [3:0] s2_awcache,
    input wire [2:0] s2_awprot,
    input wire [3:0] s2_awqos,
    input wire s2_awvalid,
    output wire s2_awready,
    input wire [63:0] s2_wdata,
    input wire [7:0] s2_wstrb,
    input wire s2_wlast,
    input wire s2_wvalid,
    output wire s2_wready,
    output wire s2_bid,
    output wire [1:0] s2_bresp,
    output wire s2_bvalid,
    input wire s2_bready,
    input wire s2_arid,
    input wire [31:0] s2_araddr,
    input wire [7:0] s2_arlen,
    input wire [2:0] s2_arsize,
    input wire [1:0] s2_arburst,
    input wire s2_arlock,
    input wire [3:0] s2_arcache,
    input wire [2:0] s2_arprot,
    input wire [3:0] s2_arqos,
    input wire s2_arvalid,
    output wire s2_arready,
    output wire s2_rid,
    output wire [63:0] s2_rdata,
    output wire [1:0] s2_rresp,
    output wire s2_rlast,
    output wire s2_rvalid,
    input wire s2_rready,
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
    reg active;reg [1:0] owner,next_owner,choice;
    wire [2:0] requests={s2_arvalid||s2_awvalid,s1_arvalid||s1_awvalid,s0_arvalid||s0_awvalid};
    integer n,candidate;
    reg found;
    always @(*)begin
        choice=next_owner;found=0;
        for(n=0;n<3;n=n+1)begin
            candidate=next_owner+n;if(candidate>=3)candidate=candidate-3;
            if(!found && requests[candidate])begin choice=candidate;found=1;end
        end
    end
    always @(posedge clk)begin
        if(reset)begin active<=0;owner<=0;next_owner<=0;end
        else if(!active)begin if(found)begin owner<=choice;active<=1;end end
        else if((m_bvalid && m_bready) || (m_rvalid && m_rready && m_rlast))begin
            active<=0;next_owner<=owner==2?0:owner+1;
        end
    end
    assign m_awid=(owner==0?s0_awid:owner==1?s1_awid:s2_awid);
    assign m_awaddr=(owner==0?s0_awaddr:owner==1?s1_awaddr:s2_awaddr);
    assign m_awlen=(owner==0?s0_awlen:owner==1?s1_awlen:s2_awlen);
    assign m_awsize=(owner==0?s0_awsize:owner==1?s1_awsize:s2_awsize);
    assign m_awburst=(owner==0?s0_awburst:owner==1?s1_awburst:s2_awburst);
    assign m_awlock=(owner==0?s0_awlock:owner==1?s1_awlock:s2_awlock);
    assign m_awcache=(owner==0?s0_awcache:owner==1?s1_awcache:s2_awcache);
    assign m_awprot=(owner==0?s0_awprot:owner==1?s1_awprot:s2_awprot);
    assign m_awqos=(owner==0?s0_awqos:owner==1?s1_awqos:s2_awqos);
    assign m_awvalid=!reset && active && (owner==0?s0_awvalid:owner==1?s1_awvalid:s2_awvalid);
    assign s0_awready=active && owner==0?m_awready:1'b0;
    assign s1_awready=active && owner==1?m_awready:1'b0;
    assign s2_awready=active && owner==2?m_awready:1'b0;
    assign m_wdata=(owner==0?s0_wdata:owner==1?s1_wdata:s2_wdata);
    assign m_wstrb=(owner==0?s0_wstrb:owner==1?s1_wstrb:s2_wstrb);
    assign m_wlast=(owner==0?s0_wlast:owner==1?s1_wlast:s2_wlast);
    assign m_wvalid=!reset && active && (owner==0?s0_wvalid:owner==1?s1_wvalid:s2_wvalid);
    assign s0_wready=active && owner==0?m_wready:1'b0;
    assign s1_wready=active && owner==1?m_wready:1'b0;
    assign s2_wready=active && owner==2?m_wready:1'b0;
    assign s0_bid=active && owner==0?m_bid:1'b0;
    assign s1_bid=active && owner==1?m_bid:1'b0;
    assign s2_bid=active && owner==2?m_bid:1'b0;
    assign s0_bresp=active && owner==0?m_bresp:2'b0;
    assign s1_bresp=active && owner==1?m_bresp:2'b0;
    assign s2_bresp=active && owner==2?m_bresp:2'b0;
    assign s0_bvalid=active && owner==0?m_bvalid:1'b0;
    assign s1_bvalid=active && owner==1?m_bvalid:1'b0;
    assign s2_bvalid=active && owner==2?m_bvalid:1'b0;
    assign m_bready=!reset && active && (owner==0?s0_bready:owner==1?s1_bready:s2_bready);
    assign m_arid=(owner==0?s0_arid:owner==1?s1_arid:s2_arid);
    assign m_araddr=(owner==0?s0_araddr:owner==1?s1_araddr:s2_araddr);
    assign m_arlen=(owner==0?s0_arlen:owner==1?s1_arlen:s2_arlen);
    assign m_arsize=(owner==0?s0_arsize:owner==1?s1_arsize:s2_arsize);
    assign m_arburst=(owner==0?s0_arburst:owner==1?s1_arburst:s2_arburst);
    assign m_arlock=(owner==0?s0_arlock:owner==1?s1_arlock:s2_arlock);
    assign m_arcache=(owner==0?s0_arcache:owner==1?s1_arcache:s2_arcache);
    assign m_arprot=(owner==0?s0_arprot:owner==1?s1_arprot:s2_arprot);
    assign m_arqos=(owner==0?s0_arqos:owner==1?s1_arqos:s2_arqos);
    assign m_arvalid=!reset && active && (owner==0?s0_arvalid:owner==1?s1_arvalid:s2_arvalid);
    assign s0_arready=active && owner==0?m_arready:1'b0;
    assign s1_arready=active && owner==1?m_arready:1'b0;
    assign s2_arready=active && owner==2?m_arready:1'b0;
    assign s0_rid=active && owner==0?m_rid:1'b0;
    assign s1_rid=active && owner==1?m_rid:1'b0;
    assign s2_rid=active && owner==2?m_rid:1'b0;
    assign s0_rdata=active && owner==0?m_rdata:64'b0;
    assign s1_rdata=active && owner==1?m_rdata:64'b0;
    assign s2_rdata=active && owner==2?m_rdata:64'b0;
    assign s0_rresp=active && owner==0?m_rresp:2'b0;
    assign s1_rresp=active && owner==1?m_rresp:2'b0;
    assign s2_rresp=active && owner==2?m_rresp:2'b0;
    assign s0_rlast=active && owner==0?m_rlast:1'b0;
    assign s1_rlast=active && owner==1?m_rlast:1'b0;
    assign s2_rlast=active && owner==2?m_rlast:1'b0;
    assign s0_rvalid=active && owner==0?m_rvalid:1'b0;
    assign s1_rvalid=active && owner==1?m_rvalid:1'b0;
    assign s2_rvalid=active && owner==2?m_rvalid:1'b0;
    assign m_rready=!reset && active && (owner==0?s0_rready:owner==1?s1_rready:s2_rready);
endmodule
