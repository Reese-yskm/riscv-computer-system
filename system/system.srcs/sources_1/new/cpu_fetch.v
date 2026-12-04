`include "soc_defs.vh"

// ============================================================
// CPU 取指单元
//
// 功能：
// 1. 从复位地址开始取指。
// 2. 通过握手接口访问 instruction_mem。
// 3. 将指令和对应 PC 一起交给 CPU 的 ID 阶段。
// 4. 处理分支或跳转重定向，丢弃旧路径结果。
// 5. 报告取指地址未对齐或存储器访问错误。
//
// 当前结构：
// 最多一笔未完成的取指请求。
// 最多缓存一条尚未被 ID 接收的指令。
// 先保证功能正确，不实现预取队列或 Cache。
//
// fetch_enable：
// 只控制是否开始下一次取指。
// 关闭后，已经发出的请求仍需完成握手和响应接收。
// 已经缓存的指令也不会因此自动丢弃。
//
// redirect_valid：
// 表示 CPU 要跳转到 redirect_pc。
// cpu_core 应在有效跳转被确认时产生该信号。
// 跳转当周期不向 ID 交付旧指令。
//
// 跳转遇到不同状态时：
// IDLE：直接修改下一取指地址。
// SEND_REQ：保持旧请求直到接收，标记其结果需要丢弃。
// WAIT_RSP：等待旧响应，将其丢弃后从新地址取指。
// HOLD_INSTR：直接丢弃缓存的旧指令。
//
// 一旦 req_valid 已经提出，就不能因为跳转而随意撤销。
// 等待 req_ready 时，请求地址保持不变。
// 旧路径的错误响应也一起丢弃，不报告为新路径错误。
//
// instr_fault：
// 00：成功。
// 01：取指地址未按 4 字节对齐。
// 10：程序存储器返回访问错误。
//
// 当前不支持压缩指令。
// 输出错误由 cpu_core 处理，本模块不实现异常入口跳转。
// ============================================================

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
    // 直接连接 instruction_mem 的 if_req_*。
    // ========================================================

    output wire        imem_req_valid,
    input  wire        imem_req_ready,
    output wire [31:0] imem_req_addr,

    // ========================================================
    // 程序存储器取指响应端口
    // 直接连接 instruction_mem 的 if_rsp_*。
    // ========================================================

    input  wire        imem_rsp_valid,
    output wire        imem_rsp_ready,
    input  wire [31:0] imem_rsp_rdata,
    input  wire        imem_rsp_error
);

    // ========================================================
    // 状态定义
    // ========================================================

    localparam [1:0] IDLE       = 2'd0; // 等待开始取指
    localparam [1:0] SEND_REQ   = 2'd1; // 等待存储器接收请求
    localparam [1:0] WAIT_RSP   = 2'd2; // 等待存储器返回指令
    localparam [1:0] HOLD_INSTR = 2'd3; // 等待 ID 接收指令

    localparam [1:0] FAULT_NONE  = 2'b00;
    localparam [1:0] FAULT_ALIGN = 2'b01;
    localparam [1:0] FAULT_BUS   = 2'b10;

    reg [1:0] state;              // 当前取指状态

    // ========================================================
    // 地址与事务状态
    // ========================================================

    reg [31:0] next_pc;           // 下一次准备取指的地址
    reg [31:0] request_pc;        // 当前已提出请求对应的 PC

    reg discard_response;        // 当前请求属于旧路径，需要丢弃

    // ========================================================
    // 指令输出缓存
    // ========================================================

    reg [31:0] instruction_pc;    // 缓存指令对应的 PC
    reg [31:0] instruction_data;  // 缓存的指令
    reg [1:0]  instruction_fault; // 缓存的取指错误分类

    // ========================================================
    // 存储器接口
    // 跳转不能改变已经提出的取指请求。
    // ========================================================

    assign imem_req_valid =
        !reset && (state == SEND_REQ);

    assign imem_req_addr = request_pc;

    assign imem_rsp_ready =
        !reset && (state == WAIT_RSP);

    // ========================================================
    // ID 阶段接口
    // 跳转当周期直接阻止旧路径指令交付。
    // ========================================================

    assign instr_valid =
        !reset &&
        !redirect_valid &&
        (state == HOLD_INSTR);

    assign instr_pc   = instruction_pc;
    assign instr_data = instruction_data;

    assign instr_fault =
        instr_valid ? instruction_fault : FAULT_NONE;

    assign instr_error =
        instr_valid && (instruction_fault != FAULT_NONE);

    // ========================================================
    // 取指状态控制
    // ========================================================

    always @(posedge clk) begin
        if (reset) begin
            state             <= IDLE;

            next_pc           <= `SOC_RESET_PC;
            request_pc        <= `SOC_RESET_PC;
            discard_response  <= 1'b0;

            instruction_pc    <= `SOC_RESET_PC;
            instruction_data  <= 32'h0000_0013; // NOP
            instruction_fault <= FAULT_NONE;
        end
        else begin
            // 无论旧请求处于哪个阶段，都记录最新跳转目标。
            // 旧请求完成并被丢弃后，从此地址继续取指。
            if (redirect_valid)
                next_pc <= redirect_pc;

            case (state)
                IDLE: begin
                    discard_response <= 1'b0;

                    // 跳转当周期先记录目标，下周期再开始取指。
                    if (!redirect_valid && fetch_enable) begin
                        request_pc <= next_pc;

                        if (next_pc[1:0] != 2'b00) begin
                            // 未对齐地址直接形成错误结果，
                            // 不向程序存储器发送请求。
                            instruction_pc    <= next_pc;
                            instruction_data  <= 32'd0;
                            instruction_fault <= FAULT_ALIGN;

                            next_pc <= next_pc + 32'd4;
                            state   <= HOLD_INSTR;
                        end
                        else begin
                            state <= SEND_REQ;
                        end
                    end
                end

                SEND_REQ: begin
                    // 即使发生跳转，也保持当前请求直到交付。
                    if (redirect_valid)
                        discard_response <= 1'b1;

                    if (imem_req_valid && imem_req_ready) begin
                        state <= WAIT_RSP;
                    end
                end

                WAIT_RSP: begin
                    if (redirect_valid)
                        discard_response <= 1'b1;

                    if (imem_rsp_valid && imem_rsp_ready) begin
                        if (discard_response || redirect_valid) begin
                            // 丢弃旧路径的指令或错误响应。
                            // next_pc 已保存最新的跳转目标。
                            discard_response <= 1'b0;
                            state            <= IDLE;
                        end
                        else begin
                            // 必须使用当前请求保存的 PC，
                            // 不能使用已经变化的下一取指地址。
                            instruction_pc <= request_pc;

                            if (imem_rsp_error) begin
                                instruction_data  <= 32'd0;
                                instruction_fault <= FAULT_BUS;
                            end
                            else begin
                                instruction_data  <= imem_rsp_rdata;
                                instruction_fault <= FAULT_NONE;
                            end

                            next_pc <= request_pc + 32'd4;
                            state   <= HOLD_INSTR;
                        end
                    end
                end

                HOLD_INSTR: begin
                    if (redirect_valid) begin
                        // 缓存指令属于旧路径，直接丢弃。
                        instruction_fault <= FAULT_NONE;
                        state             <= IDLE;
                    end
                    else if (instr_valid && instr_ready) begin
                        // 指令已经交给 ID，允许下一次取指。
                        state <= IDLE;
                    end
                end

                default: begin
                    state             <= IDLE;
                    next_pc           <= `SOC_RESET_PC;
                    discard_response  <= 1'b0;
                    instruction_fault <= FAULT_NONE;
                end
            endcase
        end
    end

endmodule