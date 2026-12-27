// 硬件模块 | cpu_decode.v | 译码指令并生成控制信号
// ============================================================
// RV32IM 指令译码模块
//
// 基于原实验 control 模块的控制编码进行整理。
// 纯组合逻辑，不保存流水线状态。
//
// 当前支持：
// LUI、AUIPC。
// ADDI、SLTI、SLTIU、XORI、ORI、ANDI、SLLI、SRLI、SRAI。
// ADD、SUB、SLL、SLT、SLTU、XOR、SRL、SRA、OR、AND。
// JAL、JALR。
// BEQ、BNE、BLT、BGE、BLTU、BGEU。
// LB、LH、LW、LBU、LHU。
// SB、SH、SW。
// MUL、MULH、MULHSU、MULHU、DIV、DIVU、REM、REMU。
// FENCE。
// ECALL、EBREAK 的识别。
//
// 当前不支持：
// CSR、压缩指令等。
// 未支持或编码非法的指令通过 illegal 标志交给 cpu_core。
// 不允许将未支持指令静默当作正常运算执行。
//
// ECALL、EBREAK：
// 只完成分类，由 cpu_core 停止执行并记录诊断信息。
// 当前不实现 CSR、异常入口跳转和异常返回机制。
//
// FENCE：
// 标记为内存屏障，cpu_core 应在先前访存完成后允许其通过。
// 不能仅凭本模块的输出就认为已经实现内存顺序控制。
//
// 重要：
// 这些控制信号只有在对应流水级 valid 为 1 时才有效。
// 气泡、被冲刷指令不能写寄存器、发出访存或触发系统操作。
// ============================================================

module cpu_decode (
    input  wire [31:0] instr,    // 当前待译码指令

    output reg [2:0] ExtOP,      // 立即数格式，连接 imm_gen

    output reg       RegWr,      // 指令需要写回通用寄存器
    output reg       ALUAsrc,    // ALU A：0 为 rs1，1 为指令 PC
    output reg [1:0] ALUBsrc,    // ALU B：00 为 rs2，01 为立即数，10 为 4
    output reg [3:0] ALUctr,     // ALU 运算编码

    output reg [2:0] Branch,     // 分支或跳转类型

    output reg       MemtoReg,   // load：通过访存结果写回
    output reg       MemWr,      // store：需要写存储器
    output reg [2:0] MemOP,      // 访存类型，使用原指令 funct3 编码

    output reg       use_rs1,    // 指令实际使用 rs1
    output reg       use_rs2,    // 指令实际使用 rs2

    output reg       illegal,    // 指令未支持或编码非法
    output reg       is_fence,   // FENCE 内存屏障标志
    output reg [1:0] system_op,  // 00：无；01：ECALL；10：EBREAK

    output reg       is_muldiv,  // RV32M：使用独立乘除法单元
    output reg [2:0] muldiv_op   // 原始 funct3，000～111 对应八种运算
);

    // ========================================================
    // 指令字段
    // ========================================================

    wire [6:0] opcode;
    wire [2:0] funct3;
    wire [6:0] funct7;

    assign opcode = instr[6:0];
    assign funct3 = instr[14:12];
    assign funct7 = instr[31:25];

    // ========================================================
    // 控制编码
    //
    // Branch：
    // 000：不跳转
    // 001：JAL
    // 010：JALR
    // 100：相等跳转
    // 101：不等跳转
    // 110：小于跳转
    // 111：大于等于跳转
    //
    // 有符号、无符号分支由 ALUctr 选择比较方式。
    //
    // MemOP：
    // 000：LB / SB
    // 001：LH / SH
    // 010：LW / SW
    // 100：LBU
    // 101：LHU
    // ========================================================

    always @(*) begin
        // 默认无副作用，并将指令判为非法。
        // 只有明确匹配支持的编码，才清除 illegal。
        ExtOP    = 3'b000;
        RegWr    = 1'b0;
        ALUAsrc  = 1'b0;
        ALUBsrc  = 2'b00;
        ALUctr   = 4'b0000;
        Branch   = 3'b000;

        MemtoReg = 1'b0;
        MemWr    = 1'b0;
        MemOP    = 3'b010;

        use_rs1  = 1'b0;
        use_rs2  = 1'b0;

        illegal  = 1'b1;
        is_fence = 1'b0;
        system_op = 2'b00;
        is_muldiv = 1'b0;
        muldiv_op = 3'b000;

        case (opcode)
            // =================================================
            // LUI
            // =================================================

            7'b0110111: begin
                illegal = 1'b0;

                ExtOP   = 3'b001;
                RegWr   = 1'b1;
                ALUBsrc = 2'b01;
                ALUctr  = 4'b0011;
            end

            // =================================================
            // AUIPC
            // =================================================

            7'b0010111: begin
                illegal = 1'b0;

                ExtOP   = 3'b001;
                RegWr   = 1'b1;
                ALUAsrc = 1'b1;
                ALUBsrc = 2'b01;
                ALUctr  = 4'b0000;
            end

            // =================================================
            // 立即数运算
            // =================================================

            7'b0010011: begin
                ExtOP   = 3'b000;
                RegWr   = 1'b1;
                ALUBsrc = 2'b01;
                use_rs1 = 1'b1;

                case (funct3)
                    3'b000: begin
                        illegal = 1'b0;
                        ALUctr  = 4'b0000; // ADDI
                    end

                    3'b010: begin
                        illegal = 1'b0;
                        ALUctr  = 4'b0010; // SLTI
                    end

                    3'b011: begin
                        illegal = 1'b0;
                        ALUctr  = 4'b1010; // SLTIU
                    end

                    3'b100: begin
                        illegal = 1'b0;
                        ALUctr  = 4'b0100; // XORI
                    end

                    3'b110: begin
                        illegal = 1'b0;
                        ALUctr  = 4'b0110; // ORI
                    end

                    3'b111: begin
                        illegal = 1'b0;
                        ALUctr  = 4'b0111; // ANDI
                    end

                    3'b001: begin
                        if (funct7 == 7'b0000000) begin
                            illegal = 1'b0;
                            ALUctr  = 4'b0001; // SLLI
                        end
                    end

                    3'b101: begin
                        case (funct7)
                            7'b0000000: begin
                                illegal = 1'b0;
                                ALUctr  = 4'b0101; // SRLI
                            end

                            7'b0100000: begin
                                illegal = 1'b0;
                                ALUctr  = 4'b1101; // SRAI
                            end

                            default: begin
                                // 保持非法指令标志。
                            end
                        endcase
                    end

                    default: begin
                        // 保持非法指令标志。
                    end
                endcase
            end

            // =================================================
            // 寄存器运算
            // =================================================

            7'b0110011: begin
                RegWr   = 1'b1;
                use_rs1 = 1'b1;
                use_rs2 = 1'b1;

                // M 扩展独立于普通 ALU 编码。
                // 八种 funct3 都有效，结果由 cpu_core 选择。
                if (funct7 == 7'b0000001) begin
                    illegal   = 1'b0;
                    is_muldiv = 1'b1;
                    muldiv_op = funct3;
                end
                else begin
                    case ({funct7, funct3})
                        10'b0000000_000: begin
                            illegal = 1'b0;
                            ALUctr  = 4'b0000; // ADD
                        end

                        10'b0100000_000: begin
                            illegal = 1'b0;
                            ALUctr  = 4'b1000; // SUB
                        end

                        10'b0000000_001: begin
                            illegal = 1'b0;
                            ALUctr  = 4'b0001; // SLL
                        end

                        10'b0000000_010: begin
                            illegal = 1'b0;
                            ALUctr  = 4'b0010; // SLT
                        end

                        10'b0000000_011: begin
                            illegal = 1'b0;
                            ALUctr  = 4'b1010; // SLTU
                        end

                        10'b0000000_100: begin
                            illegal = 1'b0;
                            ALUctr  = 4'b0100; // XOR
                        end

                        10'b0000000_101: begin
                            illegal = 1'b0;
                            ALUctr  = 4'b0101; // SRL
                        end

                        10'b0100000_101: begin
                            illegal = 1'b0;
                            ALUctr  = 4'b1101; // SRA
                        end

                        10'b0000000_110: begin
                            illegal = 1'b0;
                            ALUctr  = 4'b0110; // OR
                        end

                        10'b0000000_111: begin
                            illegal = 1'b0;
                            ALUctr  = 4'b0111; // AND
                        end

                        default: begin
                            // 其他未支持的寄存器运算编码。
                        end
                    endcase
                end
            end

            // =================================================
            // JAL
            // ALU 计算 PC + 4，写入 rd。
            // 跳转目标由执行阶段另行计算 PC + imm。
            // =================================================

            7'b1101111: begin
                illegal = 1'b0;

                ExtOP   = 3'b100;
                RegWr   = 1'b1;
                ALUAsrc = 1'b1;
                ALUBsrc = 2'b10;
                ALUctr  = 4'b0000;
                Branch  = 3'b001;
            end

            // =================================================
            // JALR
            // 跳转目标为 (rs1 + imm) & ~1。
            // =================================================

            7'b1100111: begin
                if (funct3 == 3'b000) begin
                    illegal = 1'b0;

                    ExtOP   = 3'b000;
                    RegWr   = 1'b1;
                    ALUAsrc = 1'b1;
                    ALUBsrc = 2'b10;
                    ALUctr  = 4'b0000;
                    Branch  = 3'b010;
                    use_rs1 = 1'b1;
                end
            end

            // =================================================
            // 条件分支
            // =================================================

            7'b1100011: begin
                ExtOP   = 3'b011;
                ALUctr  = 4'b0010;

                use_rs1 = 1'b1;
                use_rs2 = 1'b1;

                case (funct3)
                    3'b000: begin
                        illegal = 1'b0;
                        Branch  = 3'b100; // BEQ
                    end

                    3'b001: begin
                        illegal = 1'b0;
                        Branch  = 3'b101; // BNE
                    end

                    3'b100: begin
                        illegal = 1'b0;
                        Branch  = 3'b110; // BLT
                    end

                    3'b101: begin
                        illegal = 1'b0;
                        Branch  = 3'b111; // BGE
                    end

                    3'b110: begin
                        illegal = 1'b0;
                        Branch  = 3'b110; // BLTU
                        ALUctr  = 4'b1010;
                    end

                    3'b111: begin
                        illegal = 1'b0;
                        Branch  = 3'b111; // BGEU
                        ALUctr  = 4'b1010;
                    end

                    default: begin
                        // 保持非法指令标志。
                    end
                endcase
            end

            // =================================================
            // Load
            // ALU 计算 rs1 + imm。
            // =================================================

            7'b0000011: begin
                ExtOP   = 3'b000;
                ALUBsrc = 2'b01;
                ALUctr  = 4'b0000;
                MemOP   = funct3;
                use_rs1 = 1'b1;

                case (funct3)
                    3'b000, // LB
                    3'b001, // LH
                    3'b010, // LW
                    3'b100, // LBU
                    3'b101: begin // LHU
                        illegal  = 1'b0;
                        RegWr    = 1'b1;
                        MemtoReg = 1'b1;
                    end

                    default: begin
                        // 保持非法指令标志。
                    end
                endcase
            end

            // =================================================
            // Store
            // ALU 计算 rs1 + imm，rs2 提供写入数据。
            // =================================================

            7'b0100011: begin
                ExtOP   = 3'b010;
                ALUBsrc = 2'b01;
                ALUctr  = 4'b0000;
                MemOP   = funct3;

                use_rs1 = 1'b1;
                use_rs2 = 1'b1;

                case (funct3)
                    3'b000, // SB
                    3'b001, // SH
                    3'b010: begin // SW
                        illegal = 1'b0;
                        MemWr   = 1'b1;
                    end

                    default: begin
                        // 保持非法指令标志。
                    end
                endcase
            end

            // =================================================
            // FENCE
            // FENCE.I 由 cpu_core 同步失效 I-Cache 并重新取下一条指令。
            // =================================================

            7'b0001111: begin
                if (funct3 == 3'b000 || funct3 == 3'b001) begin
                    illegal  = 1'b0;
                    is_fence = 1'b1;
                end
            end

            // =================================================
            // 系统指令分类
            // 当前只识别 ECALL、EBREAK。
            // =================================================

            7'b1110011: begin
                if (instr == 32'h0000_0073) begin
                    illegal   = 1'b0;
                    system_op = 2'b01; // ECALL
                end
                else if (instr == 32'h0010_0073) begin
                    illegal   = 1'b0;
                    system_op = 2'b10; // EBREAK
                end
            end

            default: begin
                // 不支持的 opcode 保持 illegal = 1。
            end
        endcase

        // 非法指令关闭所有可能产生副作用的控制。
        // cpu_core 仍须根据 illegal 停止并报告错误。
        if (illegal) begin
            RegWr     = 1'b0;
            MemtoReg  = 1'b0;
            MemWr     = 1'b0;
            Branch    = 3'b000;
            use_rs1   = 1'b0;
            use_rs2   = 1'b0;
            is_fence  = 1'b0;
            system_op = 2'b00;
            is_muldiv = 1'b0;
            muldiv_op = 3'b000;
        end
    end

endmodule