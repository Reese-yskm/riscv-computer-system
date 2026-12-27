// 硬件模块 | cached_fetch_port.v | 路由取指请求并处理过期响应
// ============================================================
// BRAM/DDR 取指路由：锁存每笔归属，复位 CPU 时排空旧响应。
// 错路由或未校准 DDR 返回取指总线错误；不对外设产生取指副作用。
// CPU reset 不复位 AXI 后端，避免模式切换留下半笔事务。
// ============================================================
module cached_fetch_port(input wire clk,reset,cancel,ddr_ready,
    input wire req_valid,output wire req_ready,input wire [31:0] req_addr,
    output wire rsp_valid,input wire rsp_ready,output wire [31:0] rsp_rdata,output wire rsp_error,
    output wire bram_req_valid,input wire bram_req_ready,output wire [31:0] bram_req_addr,
    input wire bram_rsp_valid,output wire bram_rsp_ready,input wire [31:0] bram_rsp_rdata,input wire bram_rsp_error,
    output wire cache_req_valid,input wire cache_req_ready,output wire [31:0] cache_req_addr,
    input wire cache_rsp_valid,output wire cache_rsp_ready,input wire [31:0] cache_rsp_rdata,input wire cache_rsp_error
);
    reg pending,killed;reg [1:0] owner;
    wire [1:0] target=req_addr[1:0]!=0?2:
        req_addr<32'h00010000 ? 0 :
        req_addr>=32'h80000000 && req_addr<32'h88000000 && ddr_ready?1:2;
    wire can_issue;
    assign req_ready=can_issue && (target==0?bram_req_ready:target==1?cache_req_ready:1'b1);
    assign bram_req_valid=can_issue && req_valid && target==0;
    assign cache_req_valid=can_issue && req_valid && target==1;
    assign bram_req_addr=req_addr;assign cache_req_addr=req_addr;
    wire response_available=pending && (owner==0?bram_rsp_valid:owner==1?cache_rsp_valid:1'b1);
    assign rsp_valid=!reset && !cancel && !killed && response_available;
    assign rsp_rdata=owner==0?bram_rsp_rdata:owner==1?cache_rsp_rdata:0;
    assign rsp_error=owner==0?bram_rsp_error:owner==1?cache_rsp_error:1'b1;
    wire drain=!reset && pending && (cancel || killed || rsp_ready);
    // 事务完成时直接接入下一笔请求，省去空闲周期。
    assign can_issue=!reset && !cancel && (!pending || (response_available && drain));
    assign bram_rsp_ready=drain && owner==0;
    assign cache_rsp_ready=drain && owner==1;
    always @(posedge clk)begin
        if(reset)begin pending<=0;killed<=0;owner<=0;end
        else begin
            if(cancel && pending)killed<=1;
            if(response_available && drain)begin pending<=0;killed<=0;end
            if(req_valid && req_ready)begin pending<=1;killed<=0;owner<=target;end
        end
    end
endmodule
