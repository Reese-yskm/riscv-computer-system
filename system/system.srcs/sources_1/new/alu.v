// 硬件模块 | alu.v | 执行算术、逻辑和移位运算
module alu (
    input  wire [31:0] A,        // 第一个运算操作数
    input  wire [31:0] B,        // 第二个运算操作数
    input  wire [3:0]  ALUctr,   // 运算控制编码

    output reg  [31:0] Result,   // 运算结果
    output wire        Zero,     // A、B 相等标志
    output wire        Less      // A 小于 B 标志
);

    assign Zero = (A == B);

    assign Less =
        ALUctr[3]
        ? (A < B)
        : ($signed(A) < $signed(B));

    always @(*) begin
        Result = 32'd0;

        case (ALUctr)
            4'b0000:
                Result = A + B;

            4'b1000:
                Result = A - B;

            4'b0001:
                Result = A << B[4:0];

            4'b0101:
                Result = A >> B[4:0];

            4'b1101:
                Result = $signed(A) >>> B[4:0];

            4'b0010:
                Result = {31'd0, Less};

            4'b1010:
                Result = {31'd0, Less};

            4'b0011:
                Result = B;

            4'b0100:
                Result = A ^ B;

            4'b0110:
                Result = A | B;

            4'b0111:
                Result = A & B;

            default:
                Result = 32'd0;
        endcase
    end

endmodule