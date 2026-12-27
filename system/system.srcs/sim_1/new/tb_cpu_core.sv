// 仿真模块 | tb_cpu_core.sv | 验证流水线和指令执行
`timescale 1ns / 1ps

// ============================================================
// cpu_core 独立自检仿真
//
// DUT：当前工程中的 cpu_core 及其子模块。
// 不实例化板级顶层、Clocking Wizard 或实际外设。
//
// 指令存储模型：
// 64 KiB，与基础设计的程序存储容量一致。
// 请求接收和响应都有等待。
//
// 数据存储模型：
// 只提供 0x00100000 起始的 256 字节测试窗口。
// 另外允许通过数据接口读取程序存储模型。
// 其余数据地址返回错误。
// 本模型用于 CPU 测试，不代替实际 data_mem 的容量测试。
//
// 程序直接在测试平台中生成，不依赖 C 工具链或外部文件。
// 通过 EBREAK 或预期错误停止。
// 检查寄存器、存储器、停止原因及请求稳定性。
// 扩展：八条 RV32M 指令、边界值、连续运算、前转和 load 相关。
// 乘除法采用宽位数参考模型检查，不依赖外部程序镜像。
//
// 本文件只用于仿真，不加入综合。
// ============================================================

module tb_cpu_core;

    localparam [31:0] DATA_BASE = 32'h0010_0000;

    reg clk = 1'b0;
    reg reset = 1'b1;

    always #10 clk = ~clk; // 50 MHz

    // ========================================================
    // DUT 接口
    // ========================================================

    wire        if_req_valid;
    wire        if_req_ready;
    wire [31:0] if_req_addr;

    reg         if_rsp_valid = 1'b0;
    wire        if_rsp_ready;
    reg  [31:0] if_rsp_rdata = 32'd0;
    reg         if_rsp_error = 1'b0;

    wire        data_req_valid;
    wire        data_req_ready;
    wire [31:0] data_req_addr;
    wire        data_req_write;
    wire [31:0] data_req_wdata;
    wire [3:0]  data_req_wstrb;

    reg         data_rsp_valid = 1'b0;
    wire        data_rsp_ready;
    reg  [31:0] data_rsp_rdata = 32'd0;
    reg         data_rsp_error = 1'b0;

    wire        halted;
    wire [3:0]  fault_cause;
    wire [31:0] fault_pc;
    wire [31:0] fault_value;

    wire        commit_valid;
    wire [31:0] commit_pc;
    wire [31:0] commit_instr;

    cpu_core dut (
        .clk   (clk),
        .reset (reset),

        .if_req_valid (if_req_valid),
        .if_req_ready (if_req_ready),
        .if_req_addr  (if_req_addr),

        .if_rsp_valid (if_rsp_valid),
        .if_rsp_ready (if_rsp_ready),
        .if_rsp_rdata (if_rsp_rdata),
        .if_rsp_error (if_rsp_error),

        .data_req_valid (data_req_valid),
        .data_req_ready (data_req_ready),
        .data_req_addr  (data_req_addr),
        .data_req_write (data_req_write),
        .data_req_wdata (data_req_wdata),
        .data_req_wstrb (data_req_wstrb),

        .data_rsp_valid (data_rsp_valid),
        .data_rsp_ready (data_rsp_ready),
        .data_rsp_rdata (data_rsp_rdata),
        .data_rsp_error (data_rsp_error),

        .halted      (halted),
        .fault_cause (fault_cause),
        .fault_pc    (fault_pc),
        .fault_value (fault_value),

        .commit_valid (commit_valid),
        .commit_pc    (commit_pc),
        .commit_instr (commit_instr)
    );

    // ========================================================
    // 检查计数
    // ========================================================

    integer checks = 0;
    integer errors = 0;

    task automatic check(
        input logic condition,
        input string message
    );
        begin
            checks = checks + 1;

            if (condition !== 1'b1) begin
                errors = errors + 1;

                if (errors <= 30)
                    $display(
                        "FAIL @ %0t: %s",
                        $time, message
                    );
            end
        end
    endtask

    // ========================================================
    // 存储模型及等待控制
    // ========================================================

    reg [31:0] rom [0:16383];
    reg [31:0] ram [0:63];

    integer cycle_count = 0;
    integer store_count = 0;
    integer commit_count = 0;
    integer if_wait_count = 0;
    integer data_wait_count = 0;
    integer extra_data_delay = 0; // 专项测试延长 MEM 等待，不改变默认场景。
    integer muldiv_start_count = 0;
    integer muldiv_finish_count = 0;
    integer muldiv_hold_count = 0;

    reg if_busy = 1'b0;
    integer if_delay = 0;
    reg [31:0] if_pending_data = 32'd0;
    reg if_pending_error = 1'b0;

    reg data_busy = 1'b0;
    integer data_delay = 0;
    reg [31:0] data_pending_data = 32'd0;
    reg data_pending_error = 1'b0;

    integer m;

    // 周期性阻止请求接收，检查发送端能否等待。
    assign if_req_ready =
        !reset &&
        !if_busy &&
        !if_rsp_valid &&
        (cycle_count[1:0] == 2'b00);

    assign data_req_ready =
        !reset &&
        !data_busy &&
        !data_rsp_valid &&
        (cycle_count[2:0] == 3'b000);

    always @(posedge clk) begin
        if (reset) begin
            cycle_count    <= 0;
            store_count    <= 0;
            commit_count   <= 0;
            if_wait_count  <= 0;
            data_wait_count <= 0;
            muldiv_start_count <= 0;
            muldiv_finish_count <= 0;
            muldiv_hold_count <= 0;

            if_busy          <= 1'b0;
            if_delay         <= 0;
            if_pending_data  <= 32'd0;
            if_pending_error <= 1'b0;
            if_rsp_valid     <= 1'b0;
            if_rsp_rdata     <= 32'd0;
            if_rsp_error     <= 1'b0;

            data_busy          <= 1'b0;
            data_delay         <= 0;
            data_pending_data  <= 32'd0;
            data_pending_error <= 1'b0;
            data_rsp_valid     <= 1'b0;
            data_rsp_rdata     <= 32'd0;
            data_rsp_error     <= 1'b0;

            for (m = 0; m < 64; m = m + 1)
                ram[m] <= 32'd0;
        end
        else begin
            cycle_count <= cycle_count + 1;

            if (dut.muldiv_op_valid && dut.muldiv_op_ready)
                muldiv_start_count <= muldiv_start_count + 1;
            if (dut.muldiv_result_valid && dut.muldiv_result_ready)
                muldiv_finish_count <= muldiv_finish_count + 1;
            if (dut.muldiv_result_valid && !dut.muldiv_result_ready)
                muldiv_hold_count <= muldiv_hold_count + 1;

            if (if_req_valid && !if_req_ready)
                if_wait_count <= if_wait_count + 1;

            if (data_req_valid && !data_req_ready)
                data_wait_count <= data_wait_count + 1;

            if (commit_valid) begin
                commit_count <= commit_count + 1;

                check(
                    commit_pc[1:0] == 2'b00 &&
                    commit_pc < 32'h0001_0000,
                    "Committed PC must be aligned and inside ROM"
                );

                if (commit_pc < 32'h0001_0000) begin
                    check(
                        commit_instr === rom[commit_pc[15:2]],
                        "Committed instruction must match its PC"
                    );
                end
            end

            // ------------------------------------------------
            // 取指模型
            // ------------------------------------------------

            if (if_rsp_valid && if_rsp_ready)
                if_rsp_valid <= 1'b0;

            if (if_req_valid && if_req_ready) begin
                if_busy  <= 1'b1;
                if_delay <= 1 + cycle_count[3:2];

                if ((if_req_addr[1:0] == 2'b00) &&
                    (if_req_addr < 32'h0001_0000)) begin
                    if_pending_data <= rom[if_req_addr[15:2]];
                    if_pending_error <= 1'b0;
                end
                else begin
                    if_pending_data  <= 32'd0;
                    if_pending_error <= 1'b1;
                end
            end

            if (if_busy) begin
                if (if_delay == 0) begin
                    if_busy      <= 1'b0;
                    if_rsp_valid <= 1'b1;
                    if_rsp_rdata <= if_pending_data;
                    if_rsp_error <= if_pending_error;
                end
                else begin
                    if_delay <= if_delay - 1;
                end
            end

            // ------------------------------------------------
            // 数据访问模型
            // 写操作只在请求握手时执行一次。
            // ------------------------------------------------

            if (data_rsp_valid && data_rsp_ready)
                data_rsp_valid <= 1'b0;

            if (data_req_valid && data_req_ready) begin
                data_busy  <= 1'b1;
                data_delay <= 5 + cycle_count[5:3] + extra_data_delay;

                data_pending_data  <= 32'd0;
                data_pending_error <= 1'b0;

                if (data_req_addr[1:0] != 2'b00) begin
                    data_pending_error <= 1'b1;
                end
                else if (
                    data_req_addr >= DATA_BASE &&
                    data_req_addr < DATA_BASE + 32'd256
                ) begin
                    if (data_req_write) begin
                        store_count <= store_count + 1;

                        if (data_req_wstrb[0])
                            ram[(data_req_addr - DATA_BASE) >> 2][7:0]
                                <= data_req_wdata[7:0];

                        if (data_req_wstrb[1])
                            ram[(data_req_addr - DATA_BASE) >> 2][15:8]
                                <= data_req_wdata[15:8];

                        if (data_req_wstrb[2])
                            ram[(data_req_addr - DATA_BASE) >> 2][23:16]
                                <= data_req_wdata[23:16];

                        if (data_req_wstrb[3])
                            ram[(data_req_addr - DATA_BASE) >> 2][31:24]
                                <= data_req_wdata[31:24];
                    end
                    else begin
                        data_pending_data <=
                            ram[(data_req_addr - DATA_BASE) >> 2];
                    end
                end
                else if (
                    !data_req_write &&
                    data_req_addr < 32'h0001_0000
                ) begin
                    data_pending_data <= rom[data_req_addr[15:2]];
                end
                else begin
                    data_pending_error <= 1'b1;
                end
            end

            if (data_busy) begin
                if (data_delay == 0) begin
                    data_busy      <= 1'b0;
                    data_rsp_valid <= 1'b1;
                    data_rsp_rdata <= data_pending_data;
                    data_rsp_error <= data_pending_error;
                end
                else begin
                    data_delay <= data_delay - 1;
                end
            end
        end
    end

    // ========================================================
    // 请求稳定性检查
    // 上周期 valid=1、ready=0，本周期必须继续保持请求。
    // ========================================================

    reg previous_if_wait = 1'b0;
    reg [31:0] previous_if_addr = 32'd0;

    reg previous_data_wait = 1'b0;
    reg [68:0] previous_data_request = 69'd0;

    always @(posedge clk) begin
        if (reset) begin
            previous_if_wait   <= 1'b0;
            previous_data_wait <= 1'b0;
        end
        else begin
            if (previous_if_wait) begin
                check(
                    if_req_valid &&
                    if_req_addr === previous_if_addr,
                    "Instruction request changed while waiting"
                );
            end

            if (previous_data_wait) begin
                check(
                    data_req_valid &&
                    {
                        data_req_addr,
                        data_req_write,
                        data_req_wdata,
                        data_req_wstrb
                    } === previous_data_request,
                    "Data request changed while waiting"
                );
            end

            previous_if_wait <= if_req_valid && !if_req_ready;
            previous_if_addr <= if_req_addr;

            previous_data_wait <=
                data_req_valid && !data_req_ready;

            previous_data_request <= {
                data_req_addr,
                data_req_write,
                data_req_wdata,
                data_req_wstrb
            };
        end
    end

    // ========================================================
    // 指令编码函数
    // ========================================================

    function automatic [31:0] enc_i(
        input [6:0] opcode,
        input [2:0] funct3,
        input [4:0] rd,
        input [4:0] rs1,
        input integer imm
    );
        enc_i = {imm[11:0], rs1, funct3, rd, opcode};
    endfunction

    function automatic [31:0] enc_r(
        input [6:0] funct7,
        input [2:0] funct3,
        input [4:0] rd,
        input [4:0] rs1,
        input [4:0] rs2
    );
        enc_r = {funct7, rs2, rs1, funct3, rd, 7'b0110011};
    endfunction

    function automatic [31:0] enc_s(
        input [2:0] funct3,
        input [4:0] rs1,
        input [4:0] rs2,
        input integer imm
    );
        enc_s = {
            imm[11:5], rs2, rs1, funct3,
            imm[4:0], 7'b0100011
        };
    endfunction

    function automatic [31:0] enc_b(
        input [2:0] funct3,
        input [4:0] rs1,
        input [4:0] rs2,
        input integer imm
    );
        enc_b = {
            imm[12], imm[10:5], rs2, rs1, funct3,
            imm[4:1], imm[11], 7'b1100011
        };
    endfunction

    function automatic [31:0] enc_u(
        input [6:0] opcode,
        input [4:0] rd,
        input [19:0] imm
    );
        enc_u = {imm, rd, opcode};
    endfunction

    function automatic [31:0] enc_j(
        input [4:0] rd,
        input integer imm
    );
        enc_j = {
            imm[20], imm[10:1], imm[11], imm[19:12],
            rd, 7'b1101111
        };
    endfunction

    // ========================================================
    // 程序构建及运行辅助
    // ========================================================

    integer p;
    integer n;
    integer loop_pc;
    integer end_pc;

    reg [31:0] expected_regs [0:31];
    reg [31:0] bad_instruction;

    task automatic clear_program;
        integer k;
        begin
            p = 0;

            for (k = 0; k < 16384; k = k + 1)
                rom[k] = 32'h0000_0013;

            for (k = 0; k < 32; k = k + 1)
                expected_regs[k] = 32'd0;
        end
    endtask

    task automatic emit(input [31:0] instruction);
        begin
            rom[p] = instruction;
            p = p + 1;
        end
    endtask

    task automatic reset_cpu;
        begin
            @(negedge clk);
            reset = 1'b1;

            repeat (5)
                @(negedge clk);

            reset = 1'b0;
        end
    endtask

    task automatic run_until_halt(
        input string name,
        input [3:0] expected_cause,
        input [31:0] expected_pc,
        input [31:0] expected_value
    );
        integer timeout;
        begin
            timeout = 0;

            while (!halted && timeout < 30000) begin
                @(posedge clk);
                #1;
                timeout = timeout + 1;
            end

            if (!halted) begin
                $display("FAIL: timeout in %s", name);
                $fatal(1, "CPU did not stop");
            end

            @(negedge clk);

            check(fault_cause === expected_cause,
                  $sformatf("%s: fault cause", name));

            check(fault_pc === expected_pc,
                  $sformatf("%s: fault PC", name));

            check(fault_value === expected_value,
                  $sformatf("%s: fault value", name));

            $display(
                "CASE %s: cause=%0d pc=%08x commits=%0d stores=%0d",
                name, fault_cause, fault_pc,
                commit_count, store_count
            );
        end
    endtask

    // ========================================================
    // RV32M 参考结果与常量装载
    // /、% 仅用于测试参考，CPU 除法硬件为逐位迭代。
    // ========================================================

    function automatic [31:0] reference_result(
        input logic [31:0] a,
        input logic [31:0] b,
        input logic [2:0] f
    );
        reg signed [63:0] sa, sb, ub_signed;
        reg signed [63:0] signed_product;
        reg [63:0] ua, ub, unsigned_product;
        begin
            sa = {{32{a[31]}}, a};
            sb = {{32{b[31]}}, b};
            ua = {32'd0, a};
            ub = {32'd0, b};
            ub_signed = $signed({32'd0, b});
            unsigned_product = ua * ub;
            reference_result = 32'd0;

            case (f)
                3'd0: reference_result = unsigned_product[31:0];
                3'd1: begin
                    signed_product = sa * sb;
                    reference_result = signed_product[63:32];
                end
                3'd2: begin
                    signed_product = sa * ub_signed;
                    reference_result = signed_product[63:32];
                end
                3'd3: reference_result = unsigned_product[63:32];
                3'd4, 3'd6: begin
                    if (b == 0)
                        reference_result = f[1] ? a : 32'hFFFF_FFFF;
                    else if ((a == 32'h8000_0000) &&
                             (b == 32'hFFFF_FFFF))
                        reference_result = f[1] ? 32'd0 : 32'h8000_0000;
                    else if (f[1])
                        reference_result = 32'(sa % sb);
                    else
                        reference_result = 32'(sa / sb);
                end
                3'd5: reference_result = (b == 0)
                    ? 32'hFFFF_FFFF : 32'(ua / ub);
                3'd7: reference_result = (b == 0)
                    ? a : 32'(ua % ub);
            endcase
        end
    endfunction

    task automatic emit_constant(input logic [4:0] rd,
                                 input logic [31:0] value);
        reg [31:0] rounded;
        begin
            rounded = value + 32'h0000_0800;
            emit(enc_u(7'h37, rd, rounded[31:12]));
            emit(enc_i(7'h13, 0, rd, rd, {20'd0, value[11:0]}));
        end
    endtask

    integer m_operation;
    integer m_vector;
    reg [31:0] m_a [0:11];
    reg [31:0] m_b [0:11];
    reg [31:0] m_expected;

    // ========================================================
    // 主测试
    // ========================================================

    initial begin
        clear_program();

        // ----------------------------------------------------
        // 算术、逻辑、移位、比较
        // ----------------------------------------------------

        emit(enc_u(7'h37, 20, 20'h00100)); // x20 = 数据基址
        emit(enc_i(7'h13, 0, 1, 0, -1));
        emit(enc_i(7'h13, 0, 2, 0, 7));

        emit(enc_r(7'h00, 0, 3, 2, 2));  // ADD
        emit(enc_r(7'h20, 0, 4, 3, 2));  // SUB
        emit(enc_r(7'h00, 1, 5, 2, 2));  // SLL
        emit(enc_r(7'h00, 5, 6, 1, 2));  // SRL
        emit(enc_r(7'h20, 5, 7, 1, 2));  // SRA
        emit(enc_r(7'h00, 2, 8, 1, 2));  // SLT
        emit(enc_r(7'h00, 3, 9, 1, 2));  // SLTU
        emit(enc_r(7'h00, 4, 10, 3, 2)); // XOR
        emit(enc_r(7'h00, 6, 11, 3, 2)); // OR
        emit(enc_r(7'h00, 7, 12, 3, 2)); // AND

        emit(enc_i(7'h13, 0, 0, 0, 123)); // x0 不可修改
        emit(enc_i(7'h13, 1, 13, 2, 4));  // SLLI
        emit(enc_i(7'h13, 5, 14, 1, 4));  // SRLI
        emit(enc_i(7'h13, 5, 15, 1, 12'h404)); // SRAI
        emit(enc_i(7'h13, 2, 16, 1, 0));  // SLTI
        emit(enc_i(7'h13, 3, 17, 1, 1));  // SLTIU
        emit(enc_i(7'h13, 4, 18, 2, 3));  // XORI
        emit(enc_i(7'h13, 6, 19, 2, 16)); // ORI
        emit(enc_i(7'h13, 7, 21, 1, 255));// ANDI

        emit(enc_u(7'h37, 22, 20'h12345)); // LUI

        expected_regs[23] = p * 4;
        emit(enc_u(7'h17, 23, 20'd0));     // AUIPC

        // ----------------------------------------------------
        // 整字、字节、半字读写及 load 依赖
        // ----------------------------------------------------

        emit(enc_s(2, 20, 22, 0));       // SW
        emit(enc_i(7'h03, 2, 24, 20, 0));// LW
        emit(enc_i(7'h13, 0, 24, 24, 1));// 使用 load 结果
        emit(enc_s(2, 20, 24, 4));

        emit(enc_i(7'h13, 0, 25, 0, -128));
        emit(enc_s(0, 20, 25, 1));       // SB
        emit(enc_i(7'h03, 0, 26, 20, 1));// LB
        emit(enc_i(7'h03, 4, 27, 20, 1));// LBU

        emit(enc_i(7'h13, 0, 25, 0, -2));
        emit(enc_s(1, 20, 25, 2));       // SH
        emit(enc_i(7'h03, 1, 28, 20, 2));// LH
        emit(enc_i(7'h03, 5, 29, 20, 2));// LHU
        emit(enc_i(7'h03, 2, 30, 20, 0));// LW

        emit(enc_s(2, 20, 0, 8));        // 错误路径检测位置
        emit(enc_i(7'h13, 0, 31, 0, 0));

        // ----------------------------------------------------
        // 六种 taken 分支：必须跳过后面的 store。
        // ----------------------------------------------------

        emit(enc_b(0, 2, 4, 8)); // BEQ
        emit(enc_s(2, 20, 2, 8));

        emit(enc_b(1, 1, 2, 8)); // BNE
        emit(enc_s(2, 20, 2, 8));

        emit(enc_b(4, 1, 2, 8)); // BLT
        emit(enc_s(2, 20, 2, 8));

        emit(enc_b(5, 2, 1, 8)); // BGE
        emit(enc_s(2, 20, 2, 8));

        emit(enc_b(6, 2, 1, 8)); // BLTU
        emit(enc_s(2, 20, 2, 8));

        emit(enc_b(7, 1, 2, 8)); // BGEU
        emit(enc_s(2, 20, 2, 8));

        // ----------------------------------------------------
        // 六种 not-taken 分支：每次都执行 x31++。
        // ----------------------------------------------------

        emit(enc_b(0, 1, 2, 8));
        emit(enc_i(7'h13, 0, 31, 31, 1));

        emit(enc_b(1, 2, 4, 8));
        emit(enc_i(7'h13, 0, 31, 31, 1));

        emit(enc_b(4, 2, 1, 8));
        emit(enc_i(7'h13, 0, 31, 31, 1));

        emit(enc_b(5, 1, 2, 8));
        emit(enc_i(7'h13, 0, 31, 31, 1));

        emit(enc_b(6, 1, 2, 8));
        emit(enc_i(7'h13, 0, 31, 31, 1));

        emit(enc_b(7, 2, 1, 8));
        emit(enc_i(7'h13, 0, 31, 31, 1));

        // ----------------------------------------------------
        // JAL、JALR，检查链接地址及错误路径抑制。
        // ----------------------------------------------------

        expected_regs[10] = p * 4 + 4;
        emit(enc_j(10, 8));
        emit(enc_s(2, 20, 2, 8));

        expected_regs[11] = p * 4 + 17;
        expected_regs[12] = p * 4 + 12;

        emit(enc_u(7'h17, 11, 20'd0));
        emit(enc_i(7'h13, 0, 11, 11, 17));
        emit(enc_i(7'h67, 0, 12, 11, 0));
        emit(enc_s(2, 20, 2, 8));

        // ----------------------------------------------------
        // 向后分支循环，累计五次。
        // ----------------------------------------------------

        emit(enc_i(7'h13, 0, 5, 0, 5));

        loop_pc = p * 4;

        emit(enc_i(7'h13, 0, 31, 31, 1));
        emit(enc_i(7'h13, 0, 5, 5, -1));
        emit(enc_b(1, 5, 0, loop_pc - p * 4));

        emit(32'h0000_000F); // FENCE
        emit(enc_i(7'h13, 0, 6, 0, 42));

        end_pc = p * 4;
        emit(32'h0010_0073); // EBREAK

        // EBREAK 之后的指令不能产生副作用。
        emit(enc_s(2, 20, 2, 12));
        emit(enc_i(7'h13, 0, 6, 0, 99));

        // ----------------------------------------------------
        // 最终寄存器预期
        // ----------------------------------------------------

        expected_regs[1]  = 32'hFFFF_FFFF;
        expected_regs[2]  = 32'd7;
        expected_regs[3]  = 32'd14;
        expected_regs[4]  = 32'd7;
        expected_regs[5]  = 32'd0;
        expected_regs[6]  = 32'd42;
        expected_regs[7]  = 32'hFFFF_FFFF;
        expected_regs[8]  = 32'd1;
        expected_regs[9]  = 32'd0;

        expected_regs[13] = 32'd112;
        expected_regs[14] = 32'h0FFF_FFFF;
        expected_regs[15] = 32'hFFFF_FFFF;
        expected_regs[16] = 32'd1;
        expected_regs[17] = 32'd0;
        expected_regs[18] = 32'd4;
        expected_regs[19] = 32'd23;
        expected_regs[20] = DATA_BASE;
        expected_regs[21] = 32'd255;
        expected_regs[22] = 32'h1234_5000;

        expected_regs[24] = 32'h1234_5001;
        expected_regs[25] = 32'hFFFF_FFFE;
        expected_regs[26] = 32'hFFFF_FF80;
        expected_regs[27] = 32'h0000_0080;
        expected_regs[28] = 32'hFFFF_FFFE;
        expected_regs[29] = 32'h0000_FFFE;
        expected_regs[30] = 32'hFFFE_8000;
        expected_regs[31] = 32'd11;

        reset_cpu();

        run_until_halt(
            "RV32I main",
            4'd5,
            end_pc,
            32'h0010_0073
        );

        for (n = 0; n < 32; n = n + 1) begin
            check(
                dut.u_regfile.regs[n] === expected_regs[n],
                $sformatf(
                    "x%0d: expected=%08x actual=%08x",
                    n, expected_regs[n],
                    dut.u_regfile.regs[n]
                )
            );
        end

        check(ram[0] === 32'hFFFE_8000, "Byte/halfword store");
        check(ram[1] === 32'h1234_5001, "Load result dependency");
        check(ram[2] === 32'd0, "Wrong-path store must not execute");
        check(ram[3] === 32'd0, "Younger store after fault must not execute");

        check(store_count == 5, "Stores must execute exactly once");
        check(if_wait_count > 0, "Instruction request waiting exercised");
        check(data_wait_count > 0, "Data request waiting exercised");
        check(commit_count > 50, "Main program executed enough instructions");
        check(dut.perf_retired == commit_count, "Hardware retired counter matches monitor");
        check(dut.perf_cycles > dut.perf_retired, "Cycle counter includes bubbles");
        check(dut.perf_mem_wait >= data_wait_count && dut.perf_mem_wait != 0,
              "Memory wait counter covers bus stalls");
        check(dut.perf_redirects != 0 && dut.perf_pc[1:0] == 0,
              "Taken control transfers and last retired PC are visible");

        // ----------------------------------------------------
        // RV32M 边界：八条指令均经真实译码、EX、MEM、WB。
        // 结果立即被 ADDI 和 store 使用，覆盖前转和写回。
        // ----------------------------------------------------

        m_a[0] = 0;             m_b[0] = 0;
        m_a[1] = 1;             m_b[1] = 0;
        m_a[2] = 32'hFFFF_FFFF; m_b[2] = 0;
        m_a[3] = 32'h8000_0000; m_b[3] = 32'hFFFF_FFFF;
        m_a[4] = 32'h8000_0000; m_b[4] = 1;
        m_a[5] = 32'h7FFF_FFFF; m_b[5] = 32'hFFFF_FFFF;
        m_a[6] = 32'hFFFF_FFF9; m_b[6] = 3;
        m_a[7] = 7;             m_b[7] = 32'hFFFF_FFFD;
        m_a[8] = 32'hFFFF_FFF9; m_b[8] = 32'hFFFF_FFFD;
        m_a[9] = 32'hFFFF_FFFF; m_b[9] = 32'hFFFF_FFFF;
        m_a[10] = 32'h8765_4321; m_b[10] = 32'h1234_5678;
        m_a[11] = 3;            m_b[11] = 32'h8000_0000;

        for (m_vector = 0; m_vector < 12; m_vector = m_vector + 1) begin
            for (m_operation = 0; m_operation < 8;
                 m_operation = m_operation + 1) begin
                clear_program();
                emit(enc_u(7'h37, 20, 20'h00100));
                emit_constant(1, m_a[m_vector]);
                emit_constant(2, m_b[m_vector]);
                emit(enc_r(7'h01, m_operation[2:0], 3, 1, 2));
                emit(enc_i(7'h13, 0, 4, 3, 1));
                emit(enc_s(2, 20, 3, 0));
                emit(enc_s(2, 20, 4, 4));
                end_pc = p * 4;
                emit(32'h0010_0073);
                emit(enc_s(2, 20, 1, 8));

                m_expected = reference_result(m_a[m_vector],
                                               m_b[m_vector],
                                               m_operation[2:0]);
                reset_cpu();
                run_until_halt($sformatf("RV32M op=%0d vector=%0d",
                               m_operation, m_vector),
                               5, end_pc, 32'h0010_0073);

                check(muldiv_start_count == 1 && muldiv_finish_count == 1,
                      "Each M instruction starts and completes exactly once");
                check(dut.u_regfile.regs[3] === m_expected,
                      "M instruction register result");
                check(dut.u_regfile.regs[4] === (m_expected + 32'd1),
                      "M result must forward to ALU");
                check(ram[0] === m_expected,
                      "M result must forward to store");
                check(ram[1] === (m_expected + 32'd1),
                      "Dependent ALU result must reach RAM");
                check(ram[2] === 32'd0 && store_count == 2,
                      "No younger store or duplicate M side effect");
            end
        end

        // ----------------------------------------------------
        // 混合依赖：M->M、load->DIV、M->branch，rd=rs1、rd=x0。
        // ----------------------------------------------------

        clear_program();
        emit(enc_u(7'h37, 20, 20'h00100));
        emit_constant(1, 32'hFFFF_FFF9); // -7
        emit_constant(2, 32'd3);
        emit(enc_r(7'h01, 0, 3, 1, 2)); // -21
        emit(enc_r(7'h01, 4, 4, 3, 2)); // -7
        emit(enc_r(7'h01, 6, 5, 3, 2)); // 0
        emit(enc_r(7'h01, 1, 6, 1, 2)); // 有符号乘积高位为 -1
        emit(enc_r(7'h01, 2, 7, 1, 2)); // 混合符号乘积高位为 -1
        emit(enc_r(7'h01, 3, 8, 1, 2)); // 无符号乘积高位为 2
        emit(enc_r(7'h01, 5, 9, 1, 2));
        emit(enc_r(7'h01, 7, 10, 1, 2));
        emit(enc_i(7'h13, 0, 11, 4, 8)); // 1
        emit(enc_s(2, 20, 11, 0));
        emit(enc_i(7'h03, 2, 12, 20, 0));
        emit(enc_r(7'h01, 4, 13, 3, 12)); // load->DIV = -21
        emit(enc_s(2, 20, 13, 4));
        emit(enc_b(0, 5, 0, 8));
        emit(enc_r(7'h01, 0, 14, 2, 2)); // 错误路径
        emit(enc_r(7'h01, 0, 0, 1, 2));  // rd=x0
        emit(enc_r(7'h01, 4, 0, 1, 2));  // rd=x0
        emit(enc_r(7'h01, 0, 2, 2, 2));  // rd=rs1=rs2, result 9
        emit(enc_r(7'h01, 4, 2, 2, 12)); // 9/1
        end_pc = p * 4;
        emit(32'h0010_0073);
        emit(enc_r(7'h01, 4, 15, 1, 2)); // 位于停止指令之后
        emit(enc_s(2, 20, 1, 8));

        reset_cpu();
        run_until_halt("RV32M mixed dependencies", 5, end_pc, 32'h0010_0073);
        check(dut.perf_mul_wait != 0, "Multiply and divide waiting is visible");
        check(dut.u_regfile.regs[0] === 0, "M instructions preserve x0");
        check(dut.u_regfile.regs[2] === 9, "M rd/rs1/rs2 overlap");
        check(dut.u_regfile.regs[3] === 32'hFFFF_FFEB, "MUL signed low");
        check(dut.u_regfile.regs[4] === 32'hFFFF_FFF9, "MUL to DIV dependency");
        check(dut.u_regfile.regs[5] === 0, "REM dependency");
        check(dut.u_regfile.regs[6] === 32'hFFFF_FFFF, "MULH high");
        check(dut.u_regfile.regs[7] === 32'hFFFF_FFFF, "MULHSU high");
        check(dut.u_regfile.regs[8] === 2, "MULHU high");
        check(dut.u_regfile.regs[9] === reference_result(32'hFFFF_FFF9, 3, 5),
              "DIVU unsigned dependency");
        check(dut.u_regfile.regs[10] === reference_result(32'hFFFF_FFF9, 3, 7),
              "REMU unsigned dependency");
        check(dut.u_regfile.regs[13] === 32'hFFFF_FFEB, "Load to DIV dependency");
        check(dut.u_regfile.regs[14] === 0, "Taken branch must flush wrong-path M");
        check(dut.u_regfile.regs[15] === 0, "Younger DIV must not survive stop");
        check(ram[0] === 1 && ram[1] === 32'hFFFF_FFEB && ram[2] === 0,
              "Mixed M RAM results");
        check(store_count == 2, "Mixed M stores execute once");
        check(muldiv_start_count == 13 && muldiv_finish_count == 13,
              "Mixed M instructions execute exactly once");

        // ----------------------------------------------------
        // 较老 MEM 长时间等待：年轻 DIV 可先完成，但不能越过 MEM。
        // ----------------------------------------------------

        extra_data_delay = 120;
        clear_program();
        emit(enc_u(7'h37, 20, 20'h00100));
        emit(enc_i(7'h13, 0, 1, 0, 17));
        emit(enc_i(7'h13, 0, 2, 0, 3));
        emit(enc_i(7'h03, 2, 22, 20, 0));
        emit(enc_r(7'h01, 4, 3, 1, 2));
        emit(enc_s(2, 20, 3, 4));
        end_pc = p * 4;
        emit(32'h0010_0073);
        reset_cpu();
        run_until_halt("DIV response held behind older MEM", 5,
                       end_pc, 32'h0010_0073);
        check(muldiv_hold_count > 0,
              "M response backpressure must be exercised in CPU");
        check(muldiv_start_count == 1 && muldiv_finish_count == 1,
              "Held DIV response consumed once");
        check(ram[1] === 5 && store_count == 1,
              "Held DIV must reach store exactly once");

        // ----------------------------------------------------
        // 较老访存最终报错：清除 EX 中已完成但尚未消费的 DIV。
        // ----------------------------------------------------

        clear_program();
        emit(enc_u(7'h37, 20, 20'h00600));
        emit(enc_i(7'h13, 0, 1, 0, 17));
        emit(enc_i(7'h13, 0, 2, 0, 3));
        emit(enc_i(7'h03, 2, 22, 20, 0));
        emit(enc_r(7'h01, 4, 3, 1, 2));
        emit(enc_r(7'h01, 0, 4, 1, 2));
        reset_cpu();
        run_until_halt("Older MEM fault cancels DIV", 9, 12, 32'h0060_0000);
        check(muldiv_start_count == 1 && muldiv_finish_count == 0,
              "Fault must cancel outstanding M without completing it");
        check(muldiv_hold_count > 0, "Cancelled DIV was waiting behind MEM");
        check(dut.u_regfile.regs[3] === 0 && dut.u_regfile.regs[4] === 0,
              "Younger M results must not survive older fault");
        repeat (5) @(negedge clk);
        check(!dut.muldiv_result_valid && !dut.EX_muldiv_started,
              "Fault must clear M unit and start flag");
        extra_data_delay = 0;

        // ----------------------------------------------------
        // CPU 运算中复位：新程序不能收到上次 DIV 的旧结果。
        // ----------------------------------------------------

        clear_program();
        emit(enc_i(7'h13, 0, 1, 0, 17));
        emit(enc_i(7'h13, 0, 2, 0, 3));
        emit(enc_r(7'h01, 4, 3, 1, 2));
        emit(32'h0010_0073);
        reset_cpu();
        n = 0;
        while (!dut.EX_muldiv_started && n < 2000) begin
            @(negedge clk);
            n = n + 1;
        end
        if (!dut.EX_muldiv_started) $fatal(1, "DIV did not start before reset");
        reset = 1'b1;
        clear_program();
        emit(enc_i(7'h13, 0, 3, 0, 42));
        emit(32'h0010_0073);
        repeat (5) @(negedge clk);
        reset = 1'b0;
        run_until_halt("Reset during DIV", 5, 4, 32'h0010_0073);
        check(dut.u_regfile.regs[3] === 42,
              "Reset must discard old DIV result");
        check(muldiv_start_count == 0 && muldiv_finish_count == 0,
              "New program must not inherit an outstanding M operation");

        // ----------------------------------------------------
        // 独立错误场景
        // 每次先执行一条正常写寄存器指令，
        // 检查更老的结果能否在错误停止前保留下来。
        // ----------------------------------------------------

        for (n = 0; n < 8; n = n + 1) begin
            clear_program();

            if (n == 2)
                emit(enc_u(7'h37, 20, 20'h00600));
            else if (n == 6)
                emit(enc_u(7'h37, 20, 20'd0));
            else
                emit(enc_u(7'h37, 20, 20'h00100));

            emit(enc_i(7'h13, 0, 1, 0, 9));

            case (n)
                0: bad_instruction = enc_i(7'h03, 2, 2, 20, 2);
                1: bad_instruction = enc_s(1, 20, 1, 1);
                2: bad_instruction = enc_i(7'h03, 2, 2, 20, 0);
                3: bad_instruction = enc_r(7'h02, 0, 3, 1, 1);
                4: bad_instruction = 32'h0000_0073;
                5: bad_instruction = enc_j(1, 2);
                6: bad_instruction = enc_s(2, 20, 1, 0);
                7: bad_instruction = enc_j(0, 65536);
            endcase

            emit(bad_instruction);
            emit(enc_s(2, 20, 1, 0));

            reset_cpu();

            case (n)
                0: run_until_halt(
                    "Misaligned load", 7, 8, DATA_BASE + 2
                );

                1: run_until_halt(
                    "Misaligned store", 8, 8, DATA_BASE + 1
                );

                2: run_until_halt(
                    "Data bus error", 9, 8, 32'h0060_0000
                );

                3: run_until_halt(
                    "Unsupported register instruction", 3, 8, bad_instruction
                );

                4: run_until_halt(
                    "ECALL", 4, 8, 32'h0000_0073
                );

                5: run_until_halt(
                    "Misaligned jump", 6, 8, 32'd10
                );

                6: run_until_halt(
                    "Write to program ROM", 9, 8, 32'd0
                );

                7: run_until_halt(
                    "Instruction bus error",
                    2, 32'h0001_0008, 32'h0001_0008
                );
            endcase

            check(
                dut.u_regfile.regs[1] === 32'd9,
                "Older register write must survive fault"
            );

            check(
                store_count == 0,
                "Fault and younger instructions must not write RAM"
            );

            check(
                dut.u_regfile.regs[0] === 32'd0,
                "x0 must remain zero"
            );
        end

        $display("----------------------------------------");
        $display("Checks: %0d Errors: %0d", checks, errors);

        if (errors == 0)
            $display("RESULT: PASS");
        else
            $display("RESULT: FAIL");

        $finish;
    end

    // 防止测试平台或 CPU 卡住后无限运行。
    initial begin
        #20_000_000;
        $fatal(1, "Global simulation timeout");
    end

endmodule