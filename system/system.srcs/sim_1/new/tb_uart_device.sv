// 仿真模块 | tb_uart_device.sv | 检查串口收发
`timescale 1ns / 1ps

// ============================================================
// UART 外设自检，固定真实 50 MHz、115200、8O1。
// 独立发送端按理想波特率驱动 RX；独立解码器检查 TX 帧。
// 覆盖字节顺序、FIFO 满/溢出/环回、错误帧、总线背压与复位。
// 测试代码仅用于仿真，不加入综合。
// ============================================================

module tb_uart_device;
    localparam [31:0] BASE = 32'h00600000;
    localparam real BIT_NS = 1_000_000_000.0 / 115200.0;

    reg clk = 1'b0;
    always #10 clk = ~clk;
    reg reset = 1'b1;
    reg serial_in = 1'b1;
    wire serial_out;
    reg [7:0] key_switches=1;
    reg key_button=0;

    reg req_valid = 1'b0;
    wire req_ready;
    reg [31:0] req_addr = 0;
    reg req_write = 0;
    reg [31:0] req_wdata = 0;
    reg [3:0] req_wstrb = 4'hF;
    wire rsp_valid;
    reg rsp_ready = 0;
    wire [31:0] rsp_rdata;
    wire rsp_error;

    uart_device dut (
        .key_switches(key_switches), .key_button(key_button),
        .clk(clk), .reset(reset), .uart_rx(serial_in), .uart_tx(serial_out),
        .req_valid(req_valid), .req_ready(req_ready), .req_addr(req_addr),
        .req_write(req_write), .req_wdata(req_wdata), .req_wstrb(req_wstrb),
        .rsp_valid(rsp_valid), .rsp_ready(rsp_ready),
        .rsp_rdata(rsp_rdata), .rsp_error(rsp_error)
    );

    integer checks = 0, errors = 0;
    integer i, timeout;
    reg [31:0] value;
    reg monitor_enabled = 1'b1;
    reg [7:0] observed [0:255];
    integer observed_count = 0;
    reg [7:0] decoded;
    reg sampled_parity;
    integer bit_number;

    task automatic check(input logic condition, input string message);
        begin
            checks = checks + 1;
            if (condition !== 1'b1) begin
                errors = errors + 1;
                if (errors <= 30) $display("FAIL @ %0t: %s", $time, message);
            end
        end
    endtask

    // ========================================================
    // PC 侧串口发送模型，允许注入坏奇校验和坏停止位。
    // 两帧之间只有完整停止位及任务末尾的零延迟，不强制额外间隙。
    // ========================================================

    task automatic send_byte(input logic [7:0] data,
                             input logic bad_parity,
                             input logic bad_stop,
                             input real bit_period);
        integer k;
        begin
            serial_in = 0;
            #(bit_period);
            for (k=0; k<8; k=k+1) begin
                serial_in = data[k];
                #(bit_period);
            end
            serial_in = (~(^data)) ^ bad_parity;
            #(bit_period);
            serial_in = !bad_stop;
            #(bit_period);
            serial_in = 1;
        end
    endtask

    // 按位中心独立解码 DUT 的 TX，不读取发送器内部状态。
    initial forever begin
        @(negedge serial_out);
        #(BIT_NS/2.0);
        if (monitor_enabled && !reset)
            check(serial_out === 0, "TX start bit");
        for (bit_number=0; bit_number<8; bit_number=bit_number+1) begin
            #(BIT_NS);
            decoded[bit_number] = serial_out;
        end
        #(BIT_NS);
        sampled_parity = serial_out;
        #(BIT_NS);
        if (monitor_enabled && !reset) begin
            check((^{decoded,sampled_parity}) === 1'b1, "TX odd parity");
            check(serial_out === 1'b1, "TX stop bit");
            observed[observed_count] = decoded;
            observed_count = observed_count + 1;
        end
    end

    // ========================================================
    // 总线访问：响应保持三拍，核对快照与一次副作用。
    // ========================================================

    task automatic access_bus(input logic writing,
                              input logic [31:0] address,
                              input logic [31:0] data,
                              input logic [3:0] mask,
                              input logic expected_error,
                              output logic [31:0] returned);
        integer wait_count, hold_count;
        reg [31:0] snapshot;
        reg snapshot_error;
        begin
            @(negedge clk);
            req_valid=1;
            req_write=writing;
            req_addr=address;
            req_wdata=data;
            req_wstrb=mask;
            rsp_ready=0;
            wait_count=0;
            do begin
                @(posedge clk);
                wait_count=wait_count+1;
                if (wait_count>100) $fatal(1,"Request timeout");
            end while (!req_ready);
            @(negedge clk);
            req_valid=0;
            wait_count=0;
            while (!rsp_valid) begin
                @(negedge clk);
                wait_count=wait_count+1;
                if (wait_count>100) $fatal(1,"Response timeout");
            end
            snapshot=rsp_rdata;
            snapshot_error=rsp_error;
            check(rsp_error === expected_error, "Bus response error classification");
            for (hold_count=0; hold_count<3; hold_count=hold_count+1) begin
                @(negedge clk);
                check(rsp_valid && !req_ready && rsp_rdata === snapshot &&
                      rsp_error === snapshot_error, "Response stable under backpressure");
            end
            returned=snapshot;
            rsp_ready=1;
            @(posedge clk);
            @(negedge clk);
            rsp_ready=0;
            check(!rsp_valid, "Response consumed once");
        end
    endtask

    task automatic rd(input logic [31:0] offset, input logic [31:0] expected);
        reg [31:0] result;
        begin
            access_bus(0,BASE+offset,0,4'hF,0,result);
            check(result === expected,
                  $sformatf("Register %h expected %h got %h",offset,expected,result));
        end
    endtask

    task automatic wr(input logic [31:0] offset,input logic [31:0] data);
        reg [31:0] ignored;
        access_bus(1,BASE+offset,data,4'hF,0,ignored);
    endtask

    initial begin
        repeat(6) @(negedge clk);
        reset=0;
        $display("CASE: reset state and invalid accesses");
        rd(8,6); rd(12,0); rd(16,0); rd(20,115200);
        access_bus(0,BASE+4,0,4'hF,1,value); // 空 RX
        access_bus(0,BASE,0,4'hF,1,value);   // TX 只写
        access_bus(1,BASE+8,0,4'hF,1,value);
        access_bus(1,BASE,8'h41,4'h1,1,value);
        access_bus(0,BASE+24,0,4'hF,1,value);
        access_bus(0,BASE+1,0,4'hF,1,value);
        access_bus(0,BASE+4096,0,4'hF,1,value);

        $display("CASE: cipher registers, zero key and button debounce");
        rd('h20,1); rd('h28,1); rd('h2C,0);
        wr('h20,1); wr('h24,'h41);
        rd('h24,'h41); rd('h20,'h47); rd('h2C,1);
        access_bus(1,BASE+'h24,32'h20,4'hF,1,value);
        access_bus(1,BASE+'h20,32'd2,4'hF,1,value);
        access_bus(1,BASE+'h28,32'd1,4'hF,1,value);
        rd('h2C,1); rd('h20,'h47);
        key_switches=0; repeat(5) @(negedge clk);
        wr('h20,1); rd(12,8); rd('h20,'h47); rd('h2C,1);
        wr(12,8); rd(12,0);
        key_switches=8'hA5; repeat(5) @(negedge clk);
        key_button=1; repeat(5) @(negedge clk); key_button=0;
        repeat(10) @(negedge clk); rd('h20,'h47);
        key_button=1; #10_001_000;
        rd('h20,'hA5); rd('h2C,0); rd('h28,'hA5);
        key_button=0;

        $display("CASE: short false start");
        serial_in=0; #100; serial_in=1; #(BIT_NS*2);
        rd(8,6); rd(12,0);

        $display("CASE: TX FIFO full and serialized byte order");
        // 第一字节进入移位器，后续 64 字节占满 FIFO。
        for(i=0;i<65;i=i+1) wr(0,i);
        access_bus(0,BASE+8,0,4'hF,0,value);
        check(value[4] && !value[1], "TX FIFO full flag");
        access_bus(1,BASE,32'hEE,4'hF,1,value);
        timeout=0;
        while (observed_count<65 && timeout<400000) begin
            @(negedge clk); timeout=timeout+1;
        end
        check(observed_count==65,"Exactly 65 TX bytes, no duplicate on bus stall");
        for(i=0;i<65;i=i+1)
            check(observed[i] === i[7:0],"TX FIFO ordering");
        #(BIT_NS*2); rd(8,6); rd(16,0);

        $display("CASE: back-to-back RX, wraparound and overflow");
        for(i=0;i<64;i=i+1) send_byte(i[7:0],0,0,BIT_NS);
        #(BIT_NS); rd(16,64); rd(8,15);
        send_byte(8'hEE,0,0,BIT_NS); #(BIT_NS);
        rd(12,4); rd(16,64);
        for(i=0;i<64;i=i+1) rd(4,i);
        rd(16,0); rd(8,6);
        wr(12,4); rd(12,0);

        for(i=0;i<8;i=i+1) send_byte(8'hA0+i[7:0],0,0,BIT_NS);
        #(BIT_NS);
        for(i=0;i<8;i=i+1) rd(4,32'hA0+i);

        $display("CASE: parity, stop errors and recovery");
        send_byte(8'h55,1,0,BIT_NS); #(BIT_NS); rd(12,1); rd(16,0);
        wr(12,1); rd(12,0);
        send_byte(8'hAA,0,1,BIT_NS); #(BIT_NS); rd(12,2); rd(16,0);
        wr(12,2); rd(12,0);
        send_byte(8'h33,0,0,BIT_NS*1.01); #(BIT_NS); rd(4,32'h33);
        send_byte(8'hCC,0,0,BIT_NS*0.99); #(BIT_NS); rd(4,32'hCC);

        $display("CASE: full duplex");
        wr(0,32'h5C);
        send_byte(8'hC5,0,0,BIT_NS); #(BIT_NS);
        rd(4,32'hC5);
        check(observed_count==66 && observed[65]===8'h5C,"Concurrent TX/RX");

        $display("CASE: reset clears buffered traffic and partial frame");
        send_byte(8'h81,0,0,BIT_NS); #(BIT_NS);
        monitor_enabled=0;
        wr(0,32'h77); wr(0,32'h88);
        serial_in=0; #(BIT_NS*2);
        @(negedge clk); reset=1;
        repeat(6) @(negedge clk);
        serial_in=1; reset=0;
        #(BIT_NS*22);
        monitor_enabled=1;
        rd(8,6); rd(12,0); rd(16,0);
        send_byte(8'h42,0,0,BIT_NS); #(BIT_NS); rd(4,32'h42);

        $display("----------------------------------------");
        $display("Checks: %0d Errors: %0d",checks,errors);
        if(errors==0) $display("RESULT: PASS");
        else $fatal(1,"RESULT: FAIL");
        $finish;
    end

    initial begin
        #50_000_000;
        $fatal(1,"Global UART test timeout");
    end
endmodule
