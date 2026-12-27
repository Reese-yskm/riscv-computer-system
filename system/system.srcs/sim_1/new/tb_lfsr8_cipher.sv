// 仿真模块 | tb_lfsr8_cipher.sv | 检查加解密序列
`timescale 1ns / 1ps

// ============================================================
// LFSR 加扰单元自检：遍历非零密钥和完整字符域，检查已知序列、
// 加密/解密往返、零密钥拒绝、重载与步进同拍及复位。
// 参考模型使用按位整数运算，不读取 DUT 内部工作变量。
// ============================================================
module tb_lfsr8_cipher;
    reg clk=0;
    always #10 clk=~clk;
    reg reset=1, load_key=0, step=0;
    reg [7:0] key=1, data_in=0;
    wire [7:0] state, data_out;
    wire [31:0] count;
    wire zero_key_error;
    lfsr8_cipher dut(.*);
    integer checks=0, errors=0, seed, ch, j, model_state, model_data, fb;
    reg [7:0] ciphertext [0:63];
    reg [7:0] snapshot;
    task automatic check(input logic ok,input string msg);
        checks++;
        if(ok!==1'b1) begin errors++; if(errors<20) $display("FAIL: %s",msg); end
    endtask
    task automatic load(input integer n);
        @(negedge clk); key=n[7:0]; load_key=1;
        @(negedge clk); load_key=0;
    endtask
    task automatic transform(input integer c);
        @(negedge clk); data_in=c[7:0]; step=1;
        @(negedge clk); step=0;
    endtask
    initial begin
        repeat(4) @(negedge clk); reset=0;
        check(state==1 && count==0,"reset state");
        // seed=1 的最先六个输出位全零，字符 A 不变，状态变为 0x47。
        load(1); transform(8'h41);
        check(data_out==8'h41 && state==8'h47 && count==1,"known first character");
        $display("CASE: every nonzero key and all 64 supported characters");
        for(seed=1;seed<256;seed++) begin
            load(seed); model_state=seed;
            for(ch=0;ch<64;ch++) begin
                model_data=(ch==0)?127:ch+63;
                for(j=0;j<6;j++) begin
                    model_data=model_data ^ (((model_state>>7)&1)<<j);
                    fb=((model_state>>7)^(model_state>>5)^(model_state>>4)^(model_state>>3))&1;
                    model_state=((model_state<<1)&255)|fb;
                end
                if(model_data==127) model_data=63;
                transform(ch+63);
                ciphertext[ch]=data_out;
                check(data_out==model_data && state==model_state && count==ch+1,
                      "reference stream and one step per character");
            end
            load(seed);
            for(ch=0;ch<64;ch++) begin
                transform(ciphertext[ch]);
                check(data_out==ch+63,"same key recovers original alphabet");
            end
        end
        $display("CASE: zero key, idle, simultaneous load/step and reset");
        snapshot=state;
        @(negedge clk); key=0; load_key=1; #1;
        check(zero_key_error,"reject zero key pulse");
        @(negedge clk); load_key=0;
        check(state==snapshot && count==64,"zero key preserves stream");
        repeat(4) @(negedge clk);
        check(state==snapshot && count==64,"idle does not step");
        key=1; load_key=1; step=1; data_in=8'h41;
        @(negedge clk); load_key=0; step=0;
        check(state==8'h47 && count==1 && data_out==8'h41,"load before same-cycle step");
        reset=1; @(negedge clk);
        check(state==1 && count==0,"reset discards old stream");
        $display("Checks: %0d Errors: %0d",checks,errors);
        if(errors!=0) $fatal(1,"RESULT: FAIL");
        $display("RESULT: PASS"); $finish;
    end
    initial begin #10_000_000; $fatal(1,"LFSR timeout"); end
endmodule
