// 仿真模块 | tb_uart_loader.sv | 验证镜像加载
`timescale 1ns / 1ps
`include "soc_defs.vh"

// ============================================================
// 独立加载器集成自检：真实 UART 位流、互连、IMEM、DMEM 和 CPU。
// 只缩短开关消抖，串口仍为 50 MHz / 921600 / 8O1。
// 覆盖写入/读回/字索引、边界及帧错误、错误锁定、重新加载、
// CPU 重新启动及正常运行时程序区写保护。测试不参与综合。
// ============================================================
module tb_uart_loader;
    localparam real BIT_NS=1_000_000_000.0/`SOC_UART_LOAD_BAUD;
    reg clk=0;
    always #10 clk=~clk;
    reg reset=1, select_switch=0, serial_in=1;
    wire serial_out, active;
    reg active_d=0;
    always @(posedge clk) if(reset) active_d<=0; else active_d<=active;
    wire bus_reset=reset || (active^active_d);
    wire cpu_reset=bus_reset || active;

    wire lqv,lqr,lqw,lsv,lsr,lse;
    wire [31:0] lqa,lqd,lsd;
    wire [3:0] lqm;
    uart_loader #(.DEBOUNCE_CYCLES(4)) dut(
        .clk(clk),.reset(reset),.select_switch(select_switch),
        .serial_in(serial_in),.serial_out(serial_out),.active(active),
        .req_valid(lqv),.req_ready(lqr),.req_addr(lqa),.req_write(lqw),
        .req_wdata(lqd),.req_wstrb(lqm),.rsp_valid(lsv),.rsp_ready(lsr),
        .rsp_rdata(lsd),.rsp_error(lse)
    );

    wire iqv,iqr,isv,isr,ise,cqv,cqr,cqw,csv,csr,cse;
    wire [31:0] iqa,isd,cqa,cqd,csd;
    wire [3:0] cqm;
    wire halted;
    wire [3:0] fault_cause;
    wire [31:0] fault_pc;
    cpu_core cpu(
        .clk(clk),.reset(cpu_reset),
        .if_req_valid(iqv),.if_req_ready(iqr),.if_req_addr(iqa),
        .if_rsp_valid(isv),.if_rsp_ready(isr),.if_rsp_rdata(isd),.if_rsp_error(ise),
        .data_req_valid(cqv),.data_req_ready(cqr),.data_req_addr(cqa),
        .data_req_write(cqw),.data_req_wdata(cqd),.data_req_wstrb(cqm),
        .data_rsp_valid(csv),.data_rsp_ready(csr),.data_rsp_rdata(csd),.data_rsp_error(cse),
        .halted(halted),.fault_cause(fault_cause),.fault_pc(fault_pc),
        .fault_value(),.commit_valid(),.commit_pc(),.commit_instr()
    );
    wire bqv,bqr,bqw,bsv,bsr,bse;
    wire [31:0] bqa,bqd,bsd;
    wire [3:0] bqm;
    assign bqv=active?lqv:cqv;
    assign bqa=active?lqa:cqa;
    assign bqw=active?lqw:cqw;
    assign bqd=active?lqd:cqd;
    assign bqm=active?lqm:cqm;
    assign bsr=active?lsr:csr;
    assign lqr=active && bqr;
    assign lsv=active && bsv;
    assign lsd=bsd; assign lse=bse;
    assign cqr=!active && bqr;
    assign csv=!active && bsv;
    assign csd=bsd; assign cse=bse;
    wire [8:0] dqv,dqr,dqw,dsv,dsr,dse;
    wire [287:0] dqa,dqd,dsd;
    wire [35:0] dqm;
    soc_interconnect #(.SLAVE_ENABLE(9'h003)) fabric(
        .clk(clk),.reset(bus_reset),.loader_write_enable(active),
        .cpu_req_valid(bqv),.cpu_req_ready(bqr),.cpu_req_addr(bqa),
        .cpu_req_write(bqw),.cpu_req_wdata(bqd),.cpu_req_wstrb(bqm),
        .cpu_rsp_valid(bsv),.cpu_rsp_ready(bsr),.cpu_rsp_rdata(bsd),.cpu_rsp_error(bse),
        .dev_req_valid(dqv),.dev_req_ready(dqr),.dev_req_addr(dqa),
        .dev_req_write(dqw),.dev_req_wdata(dqd),.dev_req_wstrb(dqm),
        .dev_rsp_valid(dsv),.dev_rsp_ready(dsr),.dev_rsp_rdata(dsd),.dev_rsp_error(dse)
    );
    assign dqr[8:2]=0; assign dsv[8:2]=0;
    assign dse[8:2]=0; assign dsd[287:64]=0;
    instruction_mem #(.INIT_FILE("")) imem(
        .clk(clk),.reset(bus_reset),.loader_write_enable(active),
        .if_req_valid(iqv),.if_req_ready(iqr),.if_req_addr(iqa),
        .if_rsp_valid(isv),.if_rsp_ready(isr),.if_rsp_rdata(isd),.if_rsp_error(ise),
        .data_req_valid(dqv[0]),.data_req_ready(dqr[0]),.data_req_addr(dqa[31:0]),
        .data_req_write(dqw[0]),.data_req_wdata(dqd[31:0]),.data_req_wstrb(dqm[3:0]),
        .data_rsp_valid(dsv[0]),.data_rsp_ready(dsr[0]),.data_rsp_rdata(dsd[31:0]),
        .data_rsp_error(dse[0])
    );
    data_mem #(.INIT_FILE("")) dmem(
        .clk(clk),.reset(bus_reset),
        .req_valid(dqv[1]),.req_ready(dqr[1]),.req_addr(dqa[63:32]),
        .req_write(dqw[1]),.req_wdata(dqd[63:32]),.req_wstrb(dqm[7:4]),
        .rsp_valid(dsv[1]),.rsp_ready(dsr[1]),.rsp_rdata(dsd[63:32]),.rsp_error(dse[1])
    );

    integer checks=0, errors=0, rx_head=0, rx_tail=0, bit_no;
    reg [7:0] received[0:511];
    reg [7:0] sampled;
    reg parity_sample;
    task automatic check(input logic ok,input string msg);
        checks++;
        if(ok!==1'b1) begin errors++; if(errors<20) $display("FAIL @ %0t: %s",$time,msg); end
    endtask
    // 独立 PC 接收器在位中心检查奇校验与停止位。
    initial forever begin
        @(negedge serial_out); #(BIT_NS/2);
        check(serial_out===0,"reply start bit");
        for(bit_no=0;bit_no<8;bit_no++) begin #(BIT_NS); sampled[bit_no]=serial_out; end
        #(BIT_NS); parity_sample=serial_out;
        #(BIT_NS);
        check((^{sampled,parity_sample})===1 && serial_out===1,"reply 8O1 frame");
        received[rx_tail]=sampled; rx_tail++;
    end
    task automatic send_byte(input logic [7:0] b,input logic bad_parity);
        integer k;
        serial_in=0; #(BIT_NS);
        for(k=0;k<8;k++) begin serial_in=b[k]; #(BIT_NS); end
        serial_in=(~(^b))^bad_parity; #(BIT_NS);
        serial_in=1; #(BIT_NS);
    endtask
    task automatic expect_line(input string expected);
        string got;
        integer cycles;
        reg done;
        got=""; cycles=0; done=0;
        while(!done && cycles<100000) begin
            @(negedge clk); cycles++;
            if(rx_head<rx_tail) begin
                if(received[rx_head]==10) done=1;
                else got={got,received[rx_head]};
                rx_head++;
            end
        end
        check(done && got==expected,$sformatf("reply '%s', expected '%s'",got,expected));
        // 解码器在停止位中心取样，等待剩余停止位和状态切换。
        #(BIT_NS);
    endtask
    task automatic command(input string line,input string expected);
        integer k;
        for(k=0;k<line.len();k++) send_byte(line[k],0);
        send_byte(10,0); expect_line(expected);
    endtask
    task automatic expect_halt(input logic [3:0] cause,input logic [31:0] pc);
        integer cycles;
        cycles=0;
        while(!halted && cycles<2000) begin @(negedge clk); cycles++; end
        check(halted && fault_cause==cause && fault_pc==pc,"loaded CPU program result");
    endtask
    always @(negedge clk) if(active && !reset)
        check(cpu_reset && !iqv && !cqv,"CPU cannot access memory while loading");

    // 快速协议真实连续发送，每块只等一次 ACK，覆盖载荷中的命令字符。
    task automatic block_header(input byte region,input integer index,input integer count);
        send_byte("b",0); send_byte(10,0); send_byte(region,0);
        send_byte(index[7:0],0); send_byte(index[15:8],0);
        send_byte(count[7:0],0); send_byte(count[15:8],0);
    endtask
    task automatic binary_word(input logic [31:0] value);
        integer lane;
        for(lane=0;lane<4;lane++) send_byte(value[lane*8 +: 8],0);
    endtask
    integer n;
    initial begin
        repeat(6) @(negedge clk); reset=0; select_switch=1;
        expect_line("L");
        $display("CASE: IMEM/DMEM load and word-by-word readback");
        command("r","K"); command("i","K");
        command("001000b7","K"); // lui x1,0x100：DMEM 地址
        command("0000a103","K"); // lw x2,0(x1)
        command("00100073","K"); // ebreak
        command("@00000000","K");
        command("v","001000b7"); command("v","0000a103"); command("v","00100073");
        command("@00003fff","K"); command("deadbeef","K");
        command("v","E"); // 写过最后一个字，下一索引必须报错
        command("q","E"); check(active,"error prevents run");
        command("r","K"); command("d","K"); command("12345678","K");
        command("@00000000","K"); command("v","12345678");
        command("@00008000","E"); command("q","E");
        check(active,"DMEM address bounds lock run");
        command("r","K"); command("zzzzzzzz","E"); command("q","E");
        command("r","K");
        send_byte("i",1); expect_line("E"); command("q","E");
        command("r","K");
        // 拨回 0 不自动退出，不执行正在装载的程序。
        select_switch=0; repeat(20) @(negedge clk);
        check(active,"lowering mode switch alone does not run");
        command("q","R"); expect_halt(5,8);
        check(cpu.u_regfile.regs[2]==32'h12345678,"loaded data reached CPU register");
        check(imem.ram[0]==32'h001000b7 && imem.ram[16383]==32'hdeadbeef,"IMEM retained at exit");
        $display("CASE: re-enter loader, replace program, normal CPU ROM write protection");
        select_switch=1; expect_line("L");
        command("i","K");
        command("00900093","K"); // addi x1,x0,9
        command("00102023","K"); // sw x1,0(x0)：运行模式禁止写程序区
        command("00100073","K");
        command("q","R"); expect_halt(9,4);
        check(imem.ram[0]==32'h00900093,"CPU did not overwrite its program");
        // SW14 保持为 1，q 后不能立即再次进入。
        repeat(30) @(negedge clk); check(!active,"no immediate re-entry while switch high");
        select_switch=0; repeat(20) @(negedge clk);
        select_switch=1; expect_line("L");
        $display("CASE: binary blocks, maximum payload and memory boundaries");
        block_header("d",0,256);
        for(n=0;n<256;n++) binary_word(32'h710d0a62 ^ n);
        expect_line("K");
        for(n=0;n<256;n++) check(dmem.ram[n]==(32'h710d0a62 ^ n),"binary byte order and continuous receive");
        block_header("i",16383,1); binary_word(32'h80000013); expect_line("K");
        check(imem.ram[16383]==32'h80000013,"last IMEM word allowed");
        block_header("d",32767,1); binary_word(32'hffffffff); expect_line("K");
        check(dmem.ram[32767]==32'hffffffff,"last DMEM word allowed");
        block_header("i",16383,2); expect_line("E"); command("q","E");
        check(active,"binary range failure keeps CPU reset"); command("r","K");
        block_header("d",0,0); expect_line("E"); command("r","K");
        block_header("d",0,257); expect_line("E"); command("r","K");
        block_header("x",0,1); expect_line("E"); command("r","K");
        block_header("d",0,1); send_byte(8'h71,1); expect_line("E");
        command("q","E"); check(active,"binary parity failure cannot start CPU");
        $display("Checks: %0d Errors: %0d",checks,errors);
        if(errors!=0) $fatal(1,"RESULT: FAIL");
        $display("RESULT: PASS"); $finish;
    end
    initial begin #80_000_000; $fatal(1,"Loader integration timeout"); end
endmodule
