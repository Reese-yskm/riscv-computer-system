// 仿真模块 | tb_clock_reset.sv | 检查时钟与复位时序
`timescale 1ns / 1ps

// ============================================================================
// tb_clock_reset
//
// 验证对象：
//   clock_reset -> 真实 Clocking Wizard IP：clk_wiz_sys
//
// 当前硬件约定：
//   板载输入时钟：100 MHz，周期 10 ns。
//   系统输出时钟： 50 MHz，周期 20 ns。
//   reset_btn：高电平表示按下。
//   sys_reset：高电平有效。
//   按钮按下、松开均经过约 10 ms 消抖。
//   系统复位采用异步置位、同步释放。
//
// 本测试保留真实的 10 ms 消抖时间，不缩短硬件参数。
// 因此需要运行几十毫秒的仿真时间，属于正常现象。
//
// 不检查 Clocking Wizard 精确的锁定耗时：
//   IP 仿真模型的锁定时间可能随配置变化。
//   这里只要求在规定的超时时间内完成锁定。
// ============================================================================

module tb_clock_reset;

    reg CLK100MHZ = 1'b0;
    always #5 CLK100MHZ = ~CLK100MHZ;

    reg reset_btn = 1'b0;

    wire sys_clk;
    wire sys_reset;
    wire clock_locked;

    clock_reset dut (
        .CLK100MHZ   (CLK100MHZ),
        .reset_btn   (reset_btn),
        .sys_clk     (sys_clk),
        .sys_reset   (sys_reset),
        .clock_locked(clock_locked)
    );

    integer checks = 0;
    integer errors = 0;

    integer measured_periods = 0;

    reg period_reference_valid = 1'b0;
    reg watch_no_reset = 1'b0;
    reg watch_release_edge = 1'b0;
    reg checking_finished = 1'b0;

    realtime previous_sys_edge = 0.0;
    realtime last_sys_edge = 0.0;
    realtime measured_period;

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
                        "FAIL at %0t: %s",
                        $time, message
                    );
            end
        end
    endtask

    // ------------------------------------------------------------------------
    // 等待真实 MMCM 仿真模型锁定。
    // 最大等待时间：200000 × 10 ns = 2 ms。
    // ------------------------------------------------------------------------
    task automatic wait_for_lock;
        integer cycles;
        begin
            cycles = 0;

            while ((clock_locked !== 1'b1) &&
                   (cycles < 200000)) begin
                @(posedge CLK100MHZ);
                #1;
                cycles = cycles + 1;
            end

            check(
                clock_locked === 1'b1,
                "Clocking Wizard must lock within 2 ms"
            );

            if (clock_locked !== 1'b1) begin
                $display(
                    "Cannot continue: check clk_wiz_sys simulation products."
                );
                $fatal(1, "Clock lock timeout");
            end
        end
    endtask

    // ------------------------------------------------------------------------
    // 在板载输入时钟域等待指定的复位状态。
    //
    // 使用输入时钟计时，避免系统时钟异常时任务自身永久等待。
    // timeout_cycles 单位是 10 ns。
    // ------------------------------------------------------------------------
    task automatic wait_for_reset(
        input logic expected,
        input integer timeout_cycles,
        input string message
    );
        integer cycles;
        begin
            cycles = 0;

            while ((sys_reset !== expected) &&
                   (cycles < timeout_cycles)) begin
                @(posedge CLK100MHZ);
                #1;
                cycles = cycles + 1;
            end

            check(sys_reset === expected, message);

            if (sys_reset !== expected)
                $fatal(1, "Reset state timeout");
        end
    endtask

    // 在输入时钟下降沿改变按钮，避免与采样沿重合。
    task automatic set_button(input logic pressed);
        begin
            @(negedge CLK100MHZ);
            reset_btn = pressed;
        end
    endtask

    // ------------------------------------------------------------------------
    // 测量系统时钟。
    //
    // 锁定前不检查输出周期；锁定后的第一拍仅建立时间参考。
    // 正常周期应为 20 ns。
    // ------------------------------------------------------------------------
    always @(posedge sys_clk) begin
        last_sys_edge = $realtime;

        if ((clock_locked === 1'b1) &&
            !checking_finished) begin

            if (period_reference_valid) begin
                measured_period =
                    $realtime - previous_sys_edge;

                // 只统计前 100 个稳定周期，避免重复输出大量检查。
                if (measured_periods < 100) begin
                    check(
                        (measured_period >= 19.999) &&
                        (measured_period <= 20.001),
                        "sys_clk period must be 20 ns"
                    );

                    measured_periods =
                        measured_periods + 1;
                end
            end

            previous_sys_edge = $realtime;
            period_reference_valid = 1'b1;
        end
        else begin
            period_reference_valid = 1'b0;
        end
    end

    // ------------------------------------------------------------------------
    // 监视不应发生的复位置位。
    //
    // 用于检查短按钮脉冲，以及按钮释放后的稳定运行阶段。
    // ------------------------------------------------------------------------
    always @(posedge sys_reset) begin
        if (watch_no_reset && !checking_finished)
            check(
                1'b0,
                "Unexpected reset during normal operation or short button pulse"
            );
    end

    // ------------------------------------------------------------------------
    // 复位可以异步置位，但必须在系统时钟上升沿释放。
    //
    // last_sys_edge 在时钟上升沿记录；
    // 正常同步复位寄存器在同一时刻的 NBA 阶段更新。
    // ------------------------------------------------------------------------
    always @(negedge sys_reset) begin
        if (watch_release_edge && !checking_finished) begin
            check(
                clock_locked === 1'b1,
                "Reset must not release before clock lock"
            );

            check(
                ($realtime - last_sys_edge) < 0.001,
                "Reset release must coincide with a sys_clk rising edge"
            );
        end
    end

    initial begin
        $timeformat(-6, 3, " us", 12);

        $display("CASE: startup and clock lock");

        // 避开 time 0 的寄存器初始化事件，再开启释放沿检查。
        #1;
        watch_release_edge = 1'b1;

        wait_for_lock();

        // 启动时按钮消抖状态可能使系统继续保持约 10 ms 复位。
        // 这里允许锁定后再等待最多 16 ms。
        wait_for_reset(
            1'b0,
            1600000,
            "Startup reset must release within 16 ms after lock"
        );

        // 等待足够的系统时钟，完成频率测量。
        repeat (120) @(posedge sys_clk);
        #1;

        check(
            measured_periods == 100,
            "Must measure 100 stable system clock periods"
        );

        check(
            clock_locked === 1'b1,
            "Clock must remain locked after startup"
        );

        // --------------------------------------------------------------------
        // 短按钮脉冲：1 ms，明显短于 10 ms 消抖阈值。
        // 随后再观察 12 ms，确认没有延迟触发复位。
        // --------------------------------------------------------------------
        $display("CASE: short button pulse must be ignored");

        watch_no_reset = 1'b1;

        set_button(1'b1);
        #1_000_000;

        check(
            sys_reset === 1'b0,
            "A 1 ms button pulse must not assert reset"
        );

        set_button(1'b0);
        #12_000_000;

        check(
            sys_reset === 1'b0,
            "Reset must remain released after a short button pulse"
        );

        watch_no_reset = 1'b0;

        // --------------------------------------------------------------------
        // 持续按下：前 8 ms 不应触发，之后应完成消抖并触发复位。
        // --------------------------------------------------------------------
        $display("CASE: sustained button press");

        watch_no_reset = 1'b1;

        set_button(1'b1);
        #8_000_000;

        check(
            sys_reset === 1'b0,
            "Button press must not assert reset before debounce completes"
        );

        watch_no_reset = 1'b0;

        wait_for_reset(
            1'b1,
            800000,
            "Sustained button press must assert reset"
        );

        // 持续按住，系统应保持复位，MMCM 不应因此失锁。
        #1_000_000;

        check(
            sys_reset === 1'b1,
            "Reset must remain asserted while button stays pressed"
        );

        check(
            clock_locked === 1'b1,
            "Button reset must not reset the Clocking Wizard"
        );

        // --------------------------------------------------------------------
        // 松开：前 8 ms 仍应保持复位，之后经过消抖再同步释放。
        // --------------------------------------------------------------------
        $display("CASE: button release debounce");

        set_button(1'b0);
        #8_000_000;

        check(
            sys_reset === 1'b1,
            "Reset must remain asserted before release debounce completes"
        );

        wait_for_reset(
            1'b0,
            800000,
            "Reset must release after button release debounce"
        );

        watch_no_reset = 1'b1;
        #1_000_000;

        check(
            sys_reset === 1'b0,
            "System must remain out of reset after button release"
        );

        check(
            clock_locked === 1'b1,
            "Clock must remain locked throughout button reset"
        );

        watch_no_reset = 1'b0;

        checking_finished = 1'b1;

        $display("----------------------------------------");
        $display("Checks: %0d Errors: %0d", checks, errors);

        if (errors == 0)
            $display("RESULT: PASS");
        else
            $display("RESULT: FAIL");

        $finish;
    end

    // 防止没有输出时钟或其他异常导致仿真永久等待。
    initial begin
        #100_000_000;
        $fatal(1, "Watchdog timeout: 100 ms");
    end

endmodule