`include "soc_defs.vh"

// Two-entry instruction queue with one outstanding memory request.
module cpu_fetch (
    input  wire        clk,
    input  wire        reset,

    // ========================================================
    // CPU 前端控制
    // ========================================================

    input  wire        fetch_enable,  // 允许开始下一次取指

    input  wire        redirect_valid, // 有效跳转重定向
    input  wire [31:0] redirect_pc,   // 新的取指地址

    // ========================================================
    // 送往 ID 阶段的指令接口
    // instr_valid && instr_ready 时交付一条指令。
    // ========================================================

    output wire        instr_valid,
    input  wire        instr_ready,
    output wire [31:0] instr_pc,      // 与指令对应的 PC
    output wire [31:0] instr_data,    // 32 位指令
    output wire        instr_error,   // 本次取指失败
    output wire [1:0]  instr_fault,   // 取指错误分类

    // ========================================================
    // 程序存储器取指请求端口
    // 经系统取指路由连接 BRAM 或 DDR I-Cache。
    // ========================================================

    output wire        imem_req_valid,
    input  wire        imem_req_ready,
    output wire [31:0] imem_req_addr,

    // ========================================================
    // 程序存储器取指响应端口
    // 由系统取指路由返回 BRAM 或 DDR I-Cache 响应。
    // ========================================================

    input  wire        imem_rsp_valid,
    output wire        imem_rsp_ready,
    input  wire [31:0] imem_rsp_rdata,
    input  wire        imem_rsp_error
);

    localparam [1:0] FAULT_NONE=2'b00, FAULT_ALIGN=2'b01, FAULT_BUS=2'b10;

    reg [31:0] next_pc, response_pc, held_pc;
    reg in_flight, response_discard, held, held_discard;
    reg [31:0] pcs[0:1], instructions[0:1];
    reg [1:0] faults[0:1];
    reg head, tail;
    reg [1:0] count;

    wire pop=instr_valid && instr_ready;
    wire [2:0] reserved={1'b0,count}+{2'b00,in_flight};
    wire response=imem_rsp_valid && imem_rsp_ready;
    wire start=!held && !reset && !redirect_valid && fetch_enable &&
        (!in_flight || response) && (reserved<3'd2 || pop);
    wire misaligned=start && next_pc[1:0]!=0;
    wire sent=imem_req_valid && imem_req_ready;
    wire push_response=response && !response_discard && !redirect_valid;
    wire push=push_response || misaligned;

    // The queue reserves a slot for every outstanding response. On a BRAM
    // hit, ID can pop, BRAM can return a word, and a new request can all
    // advance on the same edge.
    assign imem_req_valid=!reset && (held || (start && !misaligned));
    assign imem_req_addr=held?held_pc:next_pc;
    assign imem_rsp_ready=!reset && in_flight;
    assign instr_valid=!reset && !redirect_valid && count!=0;
    assign instr_pc=pcs[head];
    assign instr_data=instructions[head];
    assign instr_fault=instr_valid?faults[head]:FAULT_NONE;
    assign instr_error=instr_valid && instr_fault!=FAULT_NONE;

    always @(posedge clk) begin
        if(reset) begin
            next_pc<=`SOC_RESET_PC;
            response_pc<=`SOC_RESET_PC;
            held_pc<=`SOC_RESET_PC;
            in_flight<=0;response_discard<=0;held<=0;held_discard<=0;
            head<=0;tail<=0;count<=0;
        end else begin
            if(redirect_valid) next_pc<=redirect_pc;
            else if(misaligned || (sent && !(held && held_discard)))
                next_pc<=next_pc+32'd4;

            // Once asserted, retain the address until ready, even on redirect.
            if(sent) held<=0;
            else if(imem_req_valid && !held) begin
                held<=1;held_pc<=next_pc;held_discard<=0;
            end
            if(redirect_valid && held) held_discard<=1;

            if(sent) begin
                in_flight<=1;response_pc<=imem_req_addr;
                response_discard<=redirect_valid || (held && held_discard);
            end else if(response) in_flight<=0;
            else if(redirect_valid && in_flight) response_discard<=1;

            if(redirect_valid) begin
                head<=0;tail<=0;count<=0;
            end else begin
                if(pop) head<=~head;
                if(push) begin
                    pcs[tail]<=misaligned?next_pc:response_pc;
                    instructions[tail]<=misaligned || imem_rsp_error?32'd0:imem_rsp_rdata;
                    faults[tail]<=misaligned?FAULT_ALIGN:imem_rsp_error?FAULT_BUS:FAULT_NONE;
                    tail<=~tail;
                end
                case({push,pop})
                    2'b10: count<=count+2'd1;
                    2'b01: count<=count-2'd1;
                    default: count<=count;
                endcase
            end
        end
    end
endmodule
