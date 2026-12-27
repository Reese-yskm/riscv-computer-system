// 硬件模块 | cached_data_port.v | 选择数据缓存或直通访问
// ============================================================
// 数据前端：DDR 低 112 MiB 可缓存，高 16 MiB 为显存/共享缓冲不可缓存区。
// BRAM、MMIO、未校准 DDR 和关闭 Cache 时均走原有单拍路径。
// 0x00A00000：bit0 D/bit1 I 使能；+4：写 bit0/bit1 使对应 Cache 失效。
// +8 busy，+10/+14 D hit/miss，+18/+1C I hit/miss，+20/+24 容量。
// 写直达无需 clean 脏行；外部写入后仍须 invalidate，改代码须 FENCE.I。
// ============================================================
module cached_data_port(input wire clk,reset,ddr_ready,
    input wire req_valid, output wire req_ready,
    input wire [31:0] req_addr, input wire req_write,
    input wire [31:0] req_wdata, input wire [3:0] req_wstrb,
    output reg rsp_valid, input wire rsp_ready,
    output reg [31:0] rsp_rdata, output reg rsp_error,
    output wire cache_req_valid,input wire cache_req_ready,
    output wire [31:0] cache_req_addr,output wire cache_req_write,
    output wire [31:0] cache_req_wdata,output wire [3:0] cache_req_wstrb,
    input wire cache_rsp_valid,output wire cache_rsp_ready,
    input wire [31:0] cache_rsp_rdata,input wire cache_rsp_error,
    output wire bypass_req_valid,input wire bypass_req_ready,
    output wire [31:0] bypass_req_addr,output wire bypass_req_write,
    output wire [31:0] bypass_req_wdata,output wire [3:0] bypass_req_wstrb,
    input wire bypass_rsp_valid,output wire bypass_rsp_ready,
    input wire [31:0] bypass_rsp_rdata,input wire bypass_rsp_error,
    output reg d_enabled,i_enabled,d_invalidate,i_invalidate,
    input wire d_busy,i_busy,input wire [31:0] d_hits,d_misses,i_hits,i_misses
);
    reg pending;reg [1:0] owner;
    reg [31:0] control_data;reg control_error;
    wire control_hit=req_addr[31:12]==20'h00a00;
    wire cached_hit=ddr_ready && d_enabled && req_addr>=32'h80000000 && req_addr<32'h87000000;
    wire [1:0] selected=control_hit?2:cached_hit?1:0;
    assign req_ready=!reset && !pending && (selected==2?1'b1:selected==1?cache_req_ready:bypass_req_ready);
    assign cache_req_valid=!reset && !pending && req_valid && selected==1;
    assign bypass_req_valid=!reset && !pending && req_valid && selected==0;
    assign cache_req_addr=req_addr;assign bypass_req_addr=req_addr;
    assign cache_req_write=req_write;assign bypass_req_write=req_write;
    assign cache_req_wdata=req_wdata;assign bypass_req_wdata=req_wdata;
    assign cache_req_wstrb=req_wstrb;assign bypass_req_wstrb=req_wstrb;
    always @(*)begin
        rsp_valid=!reset && pending && (owner==2?1'b1:owner==1?cache_rsp_valid:bypass_rsp_valid);
        rsp_rdata=owner==2?control_data:owner==1?cache_rsp_rdata:bypass_rsp_rdata;
        rsp_error=owner==2?control_error:owner==1?cache_rsp_error:bypass_rsp_error;
    end
    assign cache_rsp_ready=pending && owner==1 && rsp_ready && !reset;
    assign bypass_rsp_ready=pending && owner==0 && rsp_ready && !reset;
    always @(posedge clk)begin
        if(reset)begin
            pending<=0;owner<=0;control_data<=0;control_error<=0;
            d_enabled<=1;i_enabled<=1;d_invalidate<=0;i_invalidate<=0;
        end else begin
            d_invalidate<=0;i_invalidate<=0;
            if(rsp_valid && rsp_ready)pending<=0;
            if(req_valid && req_ready)begin
                owner<=selected;pending<=1;control_error<=0;control_data<=0;
                if(selected==2)begin
                    if(req_addr[1:0]!=0)control_error<=1;
                    else case(req_addr[11:0])
                        0:begin
                            control_data<={30'b0,i_enabled,d_enabled};
                            if(req_write && req_wstrb[0])begin
                                if(req_wdata[31:2]!=0)control_error<=1;
                                else begin
                                    d_enabled<=req_wdata[0];i_enabled<=req_wdata[1];
                                    d_invalidate<=1;i_invalidate<=1;
                                end
                            end
                        end
                        4:if(req_write && req_wstrb[0])begin
                            if(req_wdata[31:2]!=0)control_error<=1;
                            else begin d_invalidate<=req_wdata[0];i_invalidate<=req_wdata[1];end
                        end
                        8:begin control_data<={30'b0,i_busy,d_busy};if(req_write)control_error<=1;end
                        16:begin control_data<=d_hits;if(req_write)control_error<=1;end
                        20:begin control_data<=d_misses;if(req_write)control_error<=1;end
                        24:begin control_data<=i_hits;if(req_write)control_error<=1;end
                        28:begin control_data<=i_misses;if(req_write)control_error<=1;end
                        32,36:begin control_data<=4096;if(req_write)control_error<=1;end
                        40:begin control_data<=32;if(req_write)control_error<=1;end
                        default:control_error<=1;
                    endcase
                end
            end
        end
    end
endmodule
