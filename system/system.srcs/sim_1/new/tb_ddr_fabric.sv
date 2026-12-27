// 仿真模块 | tb_ddr_fabric.sv | 检查多主机 DDR 访问
`timescale 1ns/1ps
// 实际 Vivado AXI Interconnect 与异步转换器自检；MIG 端替换为总线内存。
// CPU 50 MHz、扫描 40 MHz、UI 约 81.25 MHz，同时访问并验证返回路由。
module tb_ddr_fabric;
    reg clk=0,pclk=0,uclk=0,reset=1;
    always #10 clk=~clk;always #12.5 pclk=~pclk;always #6.154 uclk=~uclk;
    reg qv=0,qw=0,sr=0;reg [31:0] qa=0,qd=0;reg [3:0] qm=0;
    wire qr,sv,se;wire [31:0] sd;
    wire c_awid;
    wire [31:0] c_awaddr;
    wire [7:0] c_awlen;
    wire [2:0] c_awsize;
    wire [1:0] c_awburst;
    wire c_awlock;
    wire [3:0] c_awcache;
    wire [2:0] c_awprot;
    wire [3:0] c_awqos;
    wire c_awvalid;
    wire c_awready;
    wire [63:0] c_wdata;
    wire [7:0] c_wstrb;
    wire c_wlast;
    wire c_wvalid;
    wire c_wready;
    wire c_bid;
    wire [1:0] c_bresp;
    wire c_bvalid;
    wire c_bready;
    wire c_arid;
    wire [31:0] c_araddr;
    wire [7:0] c_arlen;
    wire [2:0] c_arsize;
    wire [1:0] c_arburst;
    wire c_arlock;
    wire [3:0] c_arcache;
    wire [2:0] c_arprot;
    wire [3:0] c_arqos;
    wire c_arvalid;
    wire c_arready;
    wire c_rid;
    wire [63:0] c_rdata;
    wire [1:0] c_rresp;
    wire c_rlast;
    wire c_rvalid;
    wire c_rready;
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
    wire [4:0] m_awid;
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
    wire [4:0] m_bid;
    wire [1:0] m_bresp;
    wire m_bvalid;
    wire m_bready;
    wire [4:0] m_arid;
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
    wire [4:0] m_rid;
    wire [63:0] m_rdata;
    wire [1:0] m_rresp;
    wire m_rlast;
    wire m_rvalid;
    wire m_rready;
    assign c_bid=0;assign c_rid=0;
    local_to_axi cpu(.clk(clk),.reset(reset),.req_valid(qv),.req_ready(qr),.req_addr(qa),
        .req_write(qw),.req_wdata(qd),.req_wstrb(qm),.rsp_valid(sv),.rsp_ready(sr),.rsp_rdata(sd),.rsp_error(se),
        .m_awid(c_awid),
        .m_awaddr(c_awaddr),
        .m_awlen(c_awlen),
        .m_awsize(c_awsize),
        .m_awburst(c_awburst),
        .m_awlock(c_awlock),
        .m_awcache(c_awcache),
        .m_awprot(c_awprot),
        .m_awqos(c_awqos),
        .m_awvalid(c_awvalid),
        .m_awready(c_awready),
        .m_wdata(c_wdata),
        .m_wstrb(c_wstrb),
        .m_wlast(c_wlast),
        .m_wvalid(c_wvalid),
        .m_wready(c_wready),
        .m_bid(c_bid),
        .m_bresp(c_bresp),
        .m_bvalid(c_bvalid),
        .m_bready(c_bready),
        .m_arid(c_arid),
        .m_araddr(c_araddr),
        .m_arlen(c_arlen),
        .m_arsize(c_arsize),
        .m_arburst(c_arburst),
        .m_arlock(c_arlock),
        .m_arcache(c_arcache),
        .m_arprot(c_arprot),
        .m_arqos(c_arqos),
        .m_arvalid(c_arvalid),
        .m_arready(c_arready),
        .m_rid(c_rid),
        .m_rdata(c_rdata),
        .m_rresp(c_rresp),
        .m_rlast(c_rlast),
        .m_rvalid(c_rvalid),
        .m_rready(c_rready));
    ddr_fabric_fabric_0 fabric(.ACLK(uclk),.ARESETN(!reset),.M00_ACLK(uclk),.M00_ARESETN(!reset),
        .S00_ACLK(clk),.S00_ARESETN(!reset),.S01_ACLK(pclk),.S01_ARESETN(!reset),
        .S00_AXI_arregion(4'b0),.S00_AXI_awregion(4'b0),.S01_AXI_arregion(4'b0),.S01_AXI_awregion(4'b0),
.S00_AXI_awid(4'b0),
.S00_AXI_awaddr(c_awaddr),
.S00_AXI_awlen(c_awlen),
.S00_AXI_awsize(c_awsize),
.S00_AXI_awburst(c_awburst),
.S00_AXI_awlock(c_awlock),
.S00_AXI_awcache(c_awcache),
.S00_AXI_awprot(c_awprot),
.S00_AXI_awqos(c_awqos),
.S00_AXI_awvalid(c_awvalid),
.S00_AXI_awready(c_awready),
.S00_AXI_wdata(c_wdata),
.S00_AXI_wstrb(c_wstrb),
.S00_AXI_wlast(c_wlast),
.S00_AXI_wvalid(c_wvalid),
.S00_AXI_wready(c_wready),
.S00_AXI_bid(),
.S00_AXI_bresp(c_bresp),
.S00_AXI_bvalid(c_bvalid),
.S00_AXI_bready(c_bready),
.S00_AXI_arid(4'b0),
.S00_AXI_araddr(c_araddr),
.S00_AXI_arlen(c_arlen),
.S00_AXI_arsize(c_arsize),
.S00_AXI_arburst(c_arburst),
.S00_AXI_arlock(c_arlock),
.S00_AXI_arcache(c_arcache),
.S00_AXI_arprot(c_arprot),
.S00_AXI_arqos(c_arqos),
.S00_AXI_arvalid(c_arvalid),
.S00_AXI_arready(c_arready),
.S00_AXI_rid(),
.S00_AXI_rdata(c_rdata),
.S00_AXI_rresp(c_rresp),
.S00_AXI_rlast(c_rlast),
.S00_AXI_rvalid(c_rvalid),
.S00_AXI_rready(c_rready),
.S01_AXI_awid(4'b0),
.S01_AXI_awaddr(s_awaddr),
.S01_AXI_awlen(s_awlen),
.S01_AXI_awsize(s_awsize),
.S01_AXI_awburst(s_awburst),
.S01_AXI_awlock(s_awlock),
.S01_AXI_awcache(s_awcache),
.S01_AXI_awprot(s_awprot),
.S01_AXI_awqos(s_awqos),
.S01_AXI_awvalid(s_awvalid),
.S01_AXI_awready(s_awready),
.S01_AXI_wdata(s_wdata),
.S01_AXI_wstrb(s_wstrb),
.S01_AXI_wlast(s_wlast),
.S01_AXI_wvalid(s_wvalid),
.S01_AXI_wready(s_wready),
.S01_AXI_bid(),
.S01_AXI_bresp(s_bresp),
.S01_AXI_bvalid(s_bvalid),
.S01_AXI_bready(s_bready),
.S01_AXI_arid(4'b0),
.S01_AXI_araddr(s_araddr),
.S01_AXI_arlen(s_arlen),
.S01_AXI_arsize(s_arsize),
.S01_AXI_arburst(s_arburst),
.S01_AXI_arlock(s_arlock),
.S01_AXI_arcache(s_arcache),
.S01_AXI_arprot(s_arprot),
.S01_AXI_arqos(s_arqos),
.S01_AXI_arvalid(s_arvalid),
.S01_AXI_arready(s_arready),
.S01_AXI_rid(),
.S01_AXI_rdata(s_rdata),
.S01_AXI_rresp(s_rresp),
.S01_AXI_rlast(s_rlast),
.S01_AXI_rvalid(s_rvalid),
.S01_AXI_rready(s_rready),
.M00_AXI_awid(m_awid),
.M00_AXI_awaddr(m_awaddr),
.M00_AXI_awlen(m_awlen),
.M00_AXI_awsize(m_awsize),
.M00_AXI_awburst(m_awburst),
.M00_AXI_awlock(m_awlock),
.M00_AXI_awcache(m_awcache),
.M00_AXI_awprot(m_awprot),
.M00_AXI_awqos(m_awqos),
.M00_AXI_awvalid(m_awvalid),
.M00_AXI_awready(m_awready),
.M00_AXI_wdata(m_wdata),
.M00_AXI_wstrb(m_wstrb),
.M00_AXI_wlast(m_wlast),
.M00_AXI_wvalid(m_wvalid),
.M00_AXI_wready(m_wready),
.M00_AXI_bid(m_bid),
.M00_AXI_bresp(m_bresp),
.M00_AXI_bvalid(m_bvalid),
.M00_AXI_bready(m_bready),
.M00_AXI_arid(m_arid),
.M00_AXI_araddr(m_araddr),
.M00_AXI_arlen(m_arlen),
.M00_AXI_arsize(m_arsize),
.M00_AXI_arburst(m_arburst),
.M00_AXI_arlock(m_arlock),
.M00_AXI_arcache(m_arcache),
.M00_AXI_arprot(m_arprot),
.M00_AXI_arqos(m_arqos),
.M00_AXI_arvalid(m_arvalid),
.M00_AXI_arready(m_arready),
.M00_AXI_rid(m_rid),
.M00_AXI_rdata(m_rdata),
.M00_AXI_rresp(m_rresp),
.M00_AXI_rlast(m_rlast),
.M00_AXI_rvalid(m_rvalid),
.M00_AXI_rready(m_rready));
    reg [31:0] scan_address=32'h80001000;reg scan_valid=0,scan_ready=0;
    assign s_araddr=scan_address;assign s_arvalid=scan_valid;assign s_rready=scan_ready;
    assign s_arlen=199;assign s_arsize=3;assign s_arburst=1;
    assign s_arlock=0;assign s_arcache=0;assign s_arprot=0;assign s_arqos=0;
    assign s_awvalid=0;assign s_awaddr=0;assign s_awid=0;assign s_awlen=0;
    assign s_awsize=3;assign s_awburst=1;assign s_awlock=0;assign s_awcache=0;
    assign s_awprot=0;assign s_awqos=0;assign s_wvalid=0;assign s_wdata=0;
    assign s_wstrb=0;assign s_wlast=1;assign s_bready=1;assign s_arid=0;
    reg [63:0] memory[0:1023];reg [15:0] rng=16'hace1;
    reg have_aw=0,have_w=0,bvalid=0,rvalid=0,reading=0,rlast=0;
    reg [31:0] wa,ra;reg [63:0] wd,rd;reg [7:0] ws,remaining;
    reg [4:0] wid,bid,rid;reg [2:0] rsize;
    assign m_awready=!have_aw && !bvalid && rng[0];
    assign m_wready=!have_w && !bvalid && rng[1];
    assign m_bvalid=bvalid;assign m_bresp=0;assign m_bid=bid;
    assign m_arready=!reading && !rvalid && rng[2];
    assign m_rvalid=rvalid;assign m_rdata=rd;assign m_rlast=rlast;assign m_rresp=0;assign m_rid=rid;
    integer j;
    always @(posedge uclk)begin
        rng<={rng[14:0],rng[15]^rng[13]^rng[12]^rng[10]};
        if(reset)begin have_aw<=0;have_w<=0;bvalid<=0;rvalid<=0;reading<=0;end
        else begin
            if(m_awvalid && m_awready)begin have_aw<=1;wa<=m_awaddr;wid<=m_awid;end
            if(m_wvalid && m_wready)begin have_w<=1;wd<=m_wdata;ws<=m_wstrb;end
            if(have_aw && have_w && !bvalid)begin
                for(j=0;j<8;j=j+1)if(ws[j])memory[wa[12:3]][j*8+:8]<=wd[j*8+:8];
                have_aw<=0;have_w<=0;bvalid<=1;bid<=wid;
            end
            if(bvalid && m_bready)bvalid<=0;
            if(m_arvalid && m_arready)begin
                reading<=1;ra<=m_araddr;remaining<=m_arlen;rid<=m_arid;rsize<=m_arsize;
            end
            if(reading && !rvalid && (rng[3] || rng[0]))begin
                rd<=memory[ra[12:3]];rvalid<=1;rlast<=remaining==0;
            end
            if(rvalid && m_rready)begin
                rvalid<=0;
                if(rlast)reading<=0;
                else begin remaining<=remaining-1;ra<=ra+(1<<rsize);end
            end
        end
    end
    integer checks=0,i,k,idx;reg cpu_done=0,scan_done=0;
    reg [31:0] expected[0:127],value;reg [3:0] mask;
    task access(input [31:0] addr,input wr,input [31:0] data,input [3:0] strb,input [31:0] expected_data);
        begin
            @(negedge clk);qv=1;qa=addr;qw=wr;qd=data;qm=strb;sr=0;
            do @(posedge clk);while(!qr);
            @(negedge clk);qv=0;wait(sv);
            if(se || (!wr && sd!==expected_data))$fatal(1,"CPU DDR result mismatch addr=%h got=%h expected=%h",addr,sd,expected_data);
            repeat(3)@(negedge clk);sr=1;@(posedge clk);@(negedge clk);sr=0;checks=checks+1;
        end
    endtask
    initial begin
        for(i=0;i<1024;i=i+1)memory[i]=i<512?0:(64'h5555000000000000^i);
        for(i=0;i<128;i=i+1)expected[i]=0;
        #1200;@(negedge clk);reset=0;
        for(i=0;i<256;i=i+1)begin
            idx=(i*13)%128;value=i*32'h01234567;mask=i%15+1;
            for(k=0;k<4;k=k+1)if(mask[k])expected[idx][k*8+:8]=value[k*8+:8];
            access(32'h80000000+idx*4,1,value,mask,0);
            access(32'h80000000+idx*4,0,0,0,expected[idx]);
        end
        cpu_done=1;
    end
    integer scan_pass,scan_beat;
    initial begin
        wait(!reset);
        for(scan_pass=0;scan_pass<32;scan_pass=scan_pass+1)begin
            @(negedge pclk);scan_valid=1;
            do @(posedge pclk);while(!s_arready);
            @(negedge pclk);scan_valid=0;
            for(scan_beat=0;scan_beat<200;scan_beat=scan_beat+1)begin
                scan_ready=0;repeat(2)@(negedge pclk);scan_ready=1;
                do @(posedge pclk);while(!s_rvalid);
                if(s_rresp!=0 || s_rdata!==(64'h5555000000000000^(512+scan_beat)) || s_rlast!==(scan_beat==199))
                    $fatal(1,"Scan response routing/data mismatch beat=%0d data=%h",scan_beat,s_rdata);
                checks=checks+1;@(negedge pclk);scan_ready=0;
            end
        end
        scan_done=1;
    end
    initial begin wait(cpu_done && scan_done);$display("Checks: %0d Errors: 0",checks);$display("RESULT: PASS");$finish;end
    initial begin #10000000;$fatal(1,"Fabric timeout");end
endmodule
