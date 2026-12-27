// 硬件模块 | imm_gen.v | 生成立即数
module imm_gen (
    input  wire [31:0] instr,    // 当前指令
    input  wire [2:0]  ExtOP,    // 立即数格式
    output reg  [31:0] imm      // 扩展后的立即数
);

    always @(*) begin
        imm = 32'd0;

        case (ExtOP)
            3'b000: begin
                // I 型：imm[11:0] = instr[31:20]
                imm = {
                    {20{instr[31]}},
                    instr[31:20]
                };
            end

            3'b001: begin
                // U 型：高 20 位立即数，低 12 位补零。
                imm = {
                    instr[31:12],
                    12'd0
                };
            end

            3'b010: begin
                // S 型：立即数分布在两个字段中。
                imm = {
                    {20{instr[31]}},
                    instr[31:25],
                    instr[11:7]
                };
            end

            3'b011: begin
                // B 型：最低位固定为 0。
                imm = {
                    {19{instr[31]}},
                    instr[31],
                    instr[7],
                    instr[30:25],
                    instr[11:8],
                    1'b0
                };
            end

            3'b100: begin
                // J 型：最低位固定为 0。
                imm = {
                    {11{instr[31]}},
                    instr[31],
                    instr[19:12],
                    instr[20],
                    instr[30:21],
                    1'b0
                };
            end

            default: begin
                imm = 32'd0;
            end
        endcase
    end

endmodule