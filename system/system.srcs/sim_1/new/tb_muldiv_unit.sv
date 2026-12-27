// 仿真模块 | tb_muldiv_unit.sv | 验证乘除法边界
`timescale 1ns / 1ps

// ============================================================
// muldiv_unit 独立自检仿真
//
// 覆盖全部八种 RV32M 运算、边界值组合与确定性随机输入。
// 参考模型使用宽位数有符号计算及 /、%，不复用 DUT 的迭代算法。
// 另外检查响应背压、忙时拒绝请求、运算中 flush/reset，
// 以及已有响应被清除后不会再次出现。
// 本文件仅加入 Simulation Sources，不用于综合。
// ============================================================

module tb_muldiv_unit;

    reg clk = 1'b0;
    always #10 clk = ~clk;

    reg reset = 1'b1;
    reg flush = 1'b0;
    reg op_valid = 1'b0;
    wire op_ready;
    reg [31:0] op_a = 32'd0;
    reg [31:0] op_b = 32'd0;
    reg [2:0] op_funct3 = 3'd0;
    wire result_valid;
    reg result_ready = 1'b0;
    wire [31:0] result_data;
    wire result_error;

    muldiv_unit dut (
        .clk(clk), .reset(reset), .flush(flush),
        .op_valid(op_valid), .op_ready(op_ready),
        .op_a(op_a), .op_b(op_b), .op_funct3(op_funct3),
        .result_valid(result_valid), .result_ready(result_ready),
        .result_data(result_data), .result_error(result_error)
    );

    integer checks = 0;
    integer errors = 0;
    integer i, j, operation;
    integer seed = 32'h31415926;
    reg [31:0] edges [0:9];
    reg [31:0] random_a, random_b;

    task automatic check(input logic condition, input string message);
        begin
            checks = checks + 1;
            if (condition !== 1'b1) begin
                errors = errors + 1;
                if (errors <= 30)
                    $display("FAIL @ %0t: %s", $time, message);
            end
        end
    endtask

    // ========================================================
    // 独立参考模型：显式扩展为 64 位后再计算。
    // 先处理除零和有符号溢出，避免宿主运算规则影响期望值。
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

    // ========================================================
    // 请求发送与结果检查
    // 所有驱动在下降沿更新，避免与 DUT 上升沿采样竞争。
    // ========================================================

    task automatic start_operation(
        input logic [31:0] a,
        input logic [31:0] b,
        input logic [2:0] f
    );
        integer timeout;
        begin
            @(negedge clk);
            timeout = 0;
            while (!op_ready && timeout < 50) begin
                @(negedge clk);
                timeout = timeout + 1;
            end
            if (!op_ready) $fatal(1, "Request timeout");

            op_a = a;
            op_b = b;
            op_funct3 = f;
            op_valid = 1'b1;
            result_ready = 1'b0;

            @(posedge clk);
            @(negedge clk);
            op_valid = 1'b0;

            // 接收后的外部输入变化不能改变当前运算。
            op_a = ~a;
            op_b = ~b;
            op_funct3 = ~f;
        end
    endtask

    task automatic run_operation(
        input logic [31:0] a,
        input logic [31:0] b,
        input logic [2:0] f
    );
        integer timeout, hold_cycle;
        reg [31:0] expected;
        begin
            expected = reference_result(a, b, f);
            start_operation(a, b, f);

            timeout = 0;
            while (!result_valid && timeout < 40) begin
                check(!op_ready, "Busy unit must not accept another operation");
                @(negedge clk);
                timeout = timeout + 1;
            end
            if (!result_valid) $fatal(1, "Result timeout");

            for (hold_cycle = 0; hold_cycle < 3;
                 hold_cycle = hold_cycle + 1) begin
                check(result_valid && !op_ready && !result_error &&
                      (result_data === expected),
                      $sformatf("op=%0d a=%08h b=%08h expected=%08h actual=%08h",
                                f, a, b, expected, result_data));
                @(negedge clk);
            end

            result_ready = 1'b1;
            @(posedge clk);
            @(negedge clk);
            result_ready = 1'b0;
            check(!result_valid && op_ready,
                  "Consumed response must not repeat");
        end
    endtask

    // 在乘法中、除法中、响应保持时分别清除。
    task automatic cancel_operation(
        input logic [2:0] f,
        input integer delay_cycles,
        input logic use_reset
    );
        integer k;
        begin
            start_operation(32'h87654321, 32'd7, f);
            repeat (delay_cycles) @(negedge clk);

            if (use_reset) reset = 1'b1;
            else flush = 1'b1;
            #1;
            check(!op_ready && !result_valid,
                  "Reset/flush must suppress handshakes");

            @(negedge clk);
            reset = 1'b0;
            flush = 1'b0;

            for (k = 0; k < 36; k = k + 1) begin
                #1;
                check(op_ready && !result_valid,
                      "Cancelled operation must not produce a stale response");
                @(negedge clk);
            end

            run_operation(32'd13, 32'd5, 3'd0);
        end
    endtask

    initial begin
        edges[0] = 32'd0;
        edges[1] = 32'd1;
        edges[2] = 32'd2;
        edges[3] = 32'd7;
        edges[4] = 32'hFFFF_FFFF;
        edges[5] = 32'hFFFF_FFFE;
        edges[6] = 32'h8000_0000;
        edges[7] = 32'h7FFF_FFFF;
        edges[8] = 32'h1234_5678;
        edges[9] = 32'h8765_4321;

        repeat (5) @(negedge clk);
        reset = 1'b0;

        $display("CASE: all operations and boundary combinations");
        for (i = 0; i < 10; i = i + 1)
            for (j = 0; j < 10; j = j + 1)
                for (operation = 0; operation < 8; operation = operation + 1)
                    run_operation(edges[i], edges[j], operation[2:0]);

        $display("CASE: deterministic random operands");
        for (i = 0; i < 128; i = i + 1) begin
            random_a = $random(seed);
            random_b = $random(seed);
            for (operation = 0; operation < 8; operation = operation + 1)
                run_operation(random_a, random_b, operation[2:0]);
        end

        $display("CASE: flush/reset during multiply, divide and response hold");
        cancel_operation(3'd0, 0, 1'b0);
        cancel_operation(3'd4, 5, 1'b0);
        cancel_operation(3'd7, 34, 1'b0);
        cancel_operation(3'd1, 0, 1'b1);
        cancel_operation(3'd6, 5, 1'b1);
        cancel_operation(3'd5, 34, 1'b1);

        $display("----------------------------------------");
        $display("Checks: %0d Errors: %0d", checks, errors);
        if (errors == 0) $display("RESULT: PASS");
        else $fatal(1, "RESULT: FAIL");
        $finish;
    end

    initial begin
        #10_000_000;
        $fatal(1, "Global simulation timeout");
    end

endmodule
