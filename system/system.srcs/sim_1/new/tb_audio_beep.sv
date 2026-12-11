`timescale 1ns / 1ps
`include "soc_defs.vh"

// ============================================================
// 提示音自检：真实 50 MHz，检查开漏、音调、80 ms 与复位。
// 本文件只提供测试，修改过程中不运行仿真。
// ============================================================
module tb_audio_beep;
    reg clk=0, reset=1, start=0;
    always #10 clk=~clk;
    wire busy, pwm, sd;
    audio_beep dut(.clk(clk),.reset(reset),.start(start),
                   .busy(busy),.audio_pwm(pwm),.audio_sd(sd));
    integer errors=0, checks=0, n, edges;
    reg previous;
    task automatic check(input logic ok,input string message);
        checks++;
        if(ok!==1'b1) begin errors++; $display("FAIL: %s",message); end
    endtask
    initial begin
        repeat(4) @(negedge clk);
        check(!busy && pwm===1'bz && !sd,"reset is silent");
        reset=0; @(negedge clk);
        check(!busy && (pwm===1'bz || pwm===1'b0) && sd && dut.level==128,"idle carrier is centered");
        start=1; @(negedge clk); start=0;
        check(busy,"trigger starts without software delay");
        edges=0; previous=dut.phase;
        for(n=0;n<4000000;n++) begin
            if(n==1000) start=1; else start=0;
            @(negedge clk);
            if(dut.phase!=previous) edges++;
            previous=dut.phase;
            if(pwm!==1'b0 && pwm!==1'bz) begin errors++; $fatal(1,"push-pull high is forbidden"); end
            if(n<3999999 && !busy) begin errors++; $fatal(1,"tone ended early"); end
        end
        check(!busy && edges==160,"80 ms at 1 kHz; busy trigger ignored");
        check(dut.level==128,"finished carrier returns to silence level");
        start=1; @(negedge clk); start=0; repeat(500) @(negedge clk);
        reset=1; @(negedge clk);
        check(!busy && pwm===1'bz && !sd,"reset cancels active tone");
        $display("Checks: %0d Errors: %0d",checks,errors);
        if(errors) $fatal(1,"RESULT: FAIL");
        $display("RESULT: PASS"); $finish;
    end
    initial begin #100_000_000; $fatal(1,"Audio timeout"); end
endmodule
