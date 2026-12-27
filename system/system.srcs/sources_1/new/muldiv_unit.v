// 硬件模块 | muldiv_unit.v | 执行多周期乘除法
// ============================================================
// RV32M 乘除法执行单元
//
// 当前支持：
// MUL、MULH、MULHSU、MULHU、DIV、DIVU、REM、REMU。
// 所有操作均为 32 位，使用指令原始 funct3 编码。
//
// 请求接口：
// op_valid && op_ready 时接收一次操作。
// op_a 为 rs1，op_b 为 rs2；握手后锁存所需信息。
// 每次最多一笔操作，不在响应消费当拍接收下一笔。
//
// 响应接口：
// result_valid && result_ready 时消费一次结果。
// 背压期间保持 result_data、result_error 不变。
// 正常的八种操作均不产生错误；除零和溢出按 ISA 返回结果。
//
// 运算编码：
// 000：MUL，乘积低 32 位。
// 001：MULH，有符号乘有符号，乘积高 32 位。
// 010：MULHSU，有符号 rs1 乘无符号 rs2，乘积高 32 位。
// 011：MULHU，无符号乘无符号，乘积高 32 位。
// 100：DIV，有符号商，向零截断。
// 101：DIVU，无符号商。
// 110：REM，有符号余数，非零余数与被除数同号。
// 111：REMU，无符号余数。
//
// 乘法：
// 共用一个 32×32 无符号乘积，通过高半修正处理符号。
// 请求握手的上升沿锁存乘积，下一上升沿产生响应。
// use_dsp 表达 DSP 推断意图，实际映射和时序以报告为准。
//
// 除法：
// 将操作数转换为幅值，执行 32 轮恢复余数除法，再恢复符号。
// 普通除法在请求握手后执行 32 个迭代周期。
// 除零：商全 1，余数为原始被除数。
// 有符号 0x80000000 / 0xFFFFFFFF：商 0x80000000，余数 0。
// 上述特殊情况直接生成响应，不触发 CPU 异常。
//
// 清除：
// reset 和 flush 在 clk 上升沿丢弃当前操作及未消费响应。
// 有效期间禁止握手；flush 不能接普通流水线暂停信号。
// ============================================================

module muldiv_unit (
    input  wire        clk,
    input  wire        reset,
    input  wire        flush,

    input  wire        op_valid,
    output wire        op_ready,
    input  wire [31:0] op_a,
    input  wire [31:0] op_b,
    input  wire [2:0]  op_funct3,

    output wire        result_valid,
    input  wire        result_ready,
    output wire [31:0] result_data,
    output wire        result_error
);

    // ========================================================
    // 状态与请求缓存
    // ========================================================

    localparam [1:0] STATE_IDLE = 2'd0;
    localparam [1:0] STATE_MUL  = 2'd1;
    localparam [1:0] STATE_DIV  = 2'd2;
    localparam [1:0] STATE_HOLD = 2'd3;

    reg [1:0] state;

    reg [31:0] saved_a;
    reg [31:0] saved_b;
    reg [2:0]  saved_funct3;
    reg [63:0] saved_product;

    reg [31:0] result_reg;
    reg        error_reg;

    // ========================================================
    // 乘法与高半符号修正
    // 高半减法按 32 位模运算进行，溢出自然截断。
    // ========================================================

    (* use_dsp = "yes" *) wire [63:0] unsigned_product;

    wire [31:0] signed_signed_high;
    wire [31:0] signed_unsigned_high;

    assign unsigned_product = op_a * op_b;

    assign signed_signed_high =
        saved_product[63:32]
        - (saved_a[31] ? saved_b : 32'd0)
        - (saved_b[31] ? saved_a : 32'd0);

    assign signed_unsigned_high =
        saved_product[63:32]
        - (saved_a[31] ? saved_b : 32'd0);

    // ========================================================
    // 除法输入符号与幅值
    // funct3[0]=0 的 DIV/REM 为有符号操作。
    // 负数取补码得到无符号幅值；最小负数幅值为 0x80000000。
    // ========================================================

    wire signed_division;
    wire negative_a;
    wire negative_b;
    wire [31:0] magnitude_a;
    wire [31:0] magnitude_b;

    assign signed_division = !op_funct3[0];
    assign negative_a = signed_division && op_a[31];
    assign negative_b = signed_division && op_b[31];
    assign magnitude_a = negative_a ? (~op_a + 32'd1) : op_a;
    assign magnitude_b = negative_b ? (~op_b + 32'd1) : op_b;

    // ========================================================
    // 恢复余数除法
    // 每轮将被除数下一位移入余数，比较后生成一位商。
    // quotient 最初保存被除数，迭代后逐步被商覆盖。
    // ========================================================

    reg [31:0] div_quotient;
    reg [31:0] div_remainder;
    reg [31:0] div_divisor;
    reg [5:0]  div_count;
    reg        quotient_negative;
    reg        remainder_negative;

    wire [32:0] shifted_remainder;
    wire        subtract_divisor;
    wire [32:0] reduced_remainder;
    wire [31:0] next_remainder;
    wire [31:0] next_quotient;
    wire [31:0] signed_quotient;
    wire [31:0] signed_remainder;

    assign shifted_remainder = {div_remainder, div_quotient[31]};
    assign subtract_divisor =
        shifted_remainder >= {1'b0, div_divisor};

    assign reduced_remainder = subtract_divisor
        ? shifted_remainder - {1'b0, div_divisor}
        : shifted_remainder;

    assign next_remainder = reduced_remainder[31:0];
    assign next_quotient = {div_quotient[30:0], subtract_divisor};

    assign signed_quotient = quotient_negative
        ? (~next_quotient + 32'd1) : next_quotient;

    assign signed_remainder = remainder_negative
        ? (~next_remainder + 32'd1) : next_remainder;

    // ========================================================
    // 握手与响应输出
    // 无效响应数据为零，必须根据 result_valid 判断完成。
    // ========================================================

    assign op_ready =
        !reset && !flush && (state == STATE_IDLE);

    assign result_valid =
        !reset && !flush && (state == STATE_HOLD);

    assign result_data = result_valid ? result_reg : 32'd0;
    assign result_error = result_valid && error_reg;

    // ========================================================
    // 状态更新
    // reset/flush 优先级最高，HOLD 阶段禁止重复计算。
    // ========================================================

    always @(posedge clk) begin
        if (reset || flush) begin
            state              <= STATE_IDLE;
            saved_a            <= 32'd0;
            saved_b            <= 32'd0;
            saved_funct3       <= 3'd0;
            saved_product      <= 64'd0;
            result_reg         <= 32'd0;
            error_reg          <= 1'b0;
            div_quotient       <= 32'd0;
            div_remainder      <= 32'd0;
            div_divisor        <= 32'd0;
            div_count          <= 6'd0;
            quotient_negative  <= 1'b0;
            remainder_negative <= 1'b0;
        end
        else begin
            case (state)
                STATE_IDLE: begin
                    if (op_valid && op_ready) begin
                        saved_a      <= op_a;
                        saved_b      <= op_b;
                        saved_funct3 <= op_funct3;
                        error_reg    <= 1'b0;

                        case (op_funct3)
                            3'b000, 3'b001, 3'b010, 3'b011: begin
                                saved_product <= unsigned_product;
                                state <= STATE_MUL;
                            end

                            3'b100, 3'b101, 3'b110, 3'b111: begin
                                if (op_b == 32'd0) begin
                                    // 除零不是异常，余数保留原始被除数。
                                    result_reg <= op_funct3[1]
                                        ? op_a : 32'hFFFF_FFFF;
                                    state <= STATE_HOLD;
                                end
                                else if (signed_division &&
                                         (op_a == 32'h8000_0000) &&
                                         (op_b == 32'hFFFF_FFFF)) begin
                                    result_reg <= op_funct3[1]
                                        ? 32'd0 : 32'h8000_0000;
                                    state <= STATE_HOLD;
                                end
                                else begin
                                    div_quotient  <= magnitude_a;
                                    div_remainder <= 32'd0;
                                    div_divisor   <= magnitude_b;
                                    div_count     <= 6'd0;
                                    quotient_negative <= negative_a ^ negative_b;
                                    remainder_negative <= negative_a;
                                    state <= STATE_DIV;
                                end
                            end

                            default: begin
                                // 八种二进制编码均已覆盖，保留防御分支。
                                result_reg <= 32'd0;
                                error_reg  <= 1'b1;
                                state      <= STATE_HOLD;
                            end
                        endcase
                    end
                end

                STATE_MUL: begin
                    case (saved_funct3)
                        3'b000: result_reg <= saved_product[31:0];
                        3'b001: result_reg <= signed_signed_high;
                        3'b010: result_reg <= signed_unsigned_high;
                        3'b011: result_reg <= saved_product[63:32];
                        default: begin
                            result_reg <= 32'd0;
                            error_reg  <= 1'b1;
                        end
                    endcase
                    state <= STATE_HOLD;
                end

                STATE_DIV: begin
                    div_quotient  <= next_quotient;
                    div_remainder <= next_remainder;

                    if (div_count == 6'd31) begin
                        result_reg <= saved_funct3[1]
                            ? signed_remainder : signed_quotient;
                        state <= STATE_HOLD;
                    end
                    else begin
                        div_count <= div_count + 6'd1;
                    end
                end

                STATE_HOLD: begin
                    if (result_valid && result_ready)
                        state <= STATE_IDLE;
                end

                default: begin
                    state      <= STATE_IDLE;
                    result_reg <= 32'd0;
                    error_reg  <= 1'b0;
                end
            endcase
        end
    end

endmodule
