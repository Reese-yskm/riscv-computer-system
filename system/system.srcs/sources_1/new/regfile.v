// 硬件模块 | regfile.v | 提供通用寄存器读写端口
module regfile (
    input  wire        clock,
    input  wire        reset,

    input  wire        RegWr,    // 当前上升沿允许写回

    input  wire [4:0]  Ra,       // 第一个源寄存器编号
    input  wire [4:0]  Rb,       // 第二个源寄存器编号
    input  wire [4:0]  Rw,       // 目的寄存器编号
    input  wire [31:0] busW,     // 写回数据

    output wire [31:0] busA,     // 第一个源寄存器值
    output wire [31:0] busB      // 第二个源寄存器值
);

    reg [31:0] regs [0:31];      // 通用寄存器阵列

    integer i;

    wire write_allowed;          // 本周期允许修改非零寄存器
    wire bypass_a;               // 第一个读端口命中写回旁路
    wire bypass_b;               // 第二个读端口命中写回旁路

    assign write_allowed =
        !reset && RegWr && (Rw != 5'd0);

    assign bypass_a =
        write_allowed && (Rw == Ra);

    assign bypass_b =
        write_allowed && (Rw == Rb);

    // ========================================================
    // 组合读取
    // x0 优先，其次选择同周期写回旁路。
    // ========================================================

    assign busA =
        (Ra == 5'd0)
        ? 32'd0
        : (bypass_a ? busW : regs[Ra]);

    assign busB =
        (Rb == 5'd0)
        ? 32'd0
        : (bypass_b ? busW : regs[Rb]);

    // ========================================================
    // 同步复位及写回
    // ========================================================

    always @(posedge clock) begin
        if (reset) begin
            for (i = 0; i < 32; i = i + 1)
                regs[i] <= 32'd0;
        end
        else if (write_allowed) begin
            regs[Rw] <= busW;
        end
    end

endmodule