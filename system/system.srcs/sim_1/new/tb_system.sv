// 仿真模块 | tb_system.sv | 检查系统集成
`timescale 1ns / 1ps

// ============================================================================
// 整机联调测试
//
// 实例化真实 system_top，保留真实时钟 IP 和按钮消抖逻辑。
// 仿真开始时，通过层次路径把测试指令装入程序 ROM。
//
// 注意：
//   这种 ROM 装载方式只用于仿真。
//   实际上板仍需要软件生成的程序初始化文件。
//
// CPU 执行的测试包括：
// UART 发送与接收通过板级串行回环验证，覆盖八个总线目标。
//   1. 读取开关，写入 LED。
//   2. RAM 的 SW/SB/SH、LW/LB/LBU/LH。
//   3. 从程序 ROM 的数据端口读取常量。
//   4. 写入、读取字符显存。
//   5. 写入、读取显示控制寄存器。
//   6. 读取微秒定时器。
//   7. 轮询键盘，读取真实 PS/2 接收到的字节并更新 head。
//   8. 循环计算 1+2+...+10。
//   9. 写入完成标记，以 EBREAK 停止。
//
// RAM 结果区：
//   0x00100000：开关值
//   0x00100004：混合字节写入后的 RAM 字
//   0x00100008：LB 符号扩展结果
//   0x0010000C：LBU 零扩展结果
//   0x00100010：LH 结果
//   0x00100014：ROM 常量
//   0x00100018：显存读回值
//   0x0010001C：显示起始行读回值
//   0x00100020：第一次定时器读数
//   0x00100024：第二次定时器读数
//   0x00100028：键盘字节
//   0x0010002C：消费键盘字节后的状态
//   0x00100030：求和结果
//   0x00100034：完成标记 0x600DCAFE
//   0x00100038：UART 回环字节 0x5A
//   0x0010003C：UART 配置波特率 115200
//
// 本测试检查整机连接和程序执行路径。
// 完整 VGA 像素、键盘错误帧等细节由前面的专项测试覆盖。
// ============================================================================

module tb_system;

    reg CLK100MHZ = 1'b0;
    always #5 CLK100MHZ = ~CLK100MHZ;

    reg BTNC = 1'b0;
    reg [15:0] SW = 16'hA55A;

    reg PS2_CLK  = 1'b1;
    reg PS2_DATA = 1'b1;

    wire UART_RXD_OUT;
    wire UART_CTS;
    wire [15:0] LED;
    wire [3:0] VGA_R;
    wire [3:0] VGA_G;
    wire [3:0] VGA_B;
    wire VGA_HS;
    wire VGA_VS;

    wire audio_pwm, audio_sd;
    system_top #(
        .ENABLE_DDR(0),
        .PROGRAM_INIT_FILE(""),
        .FONT_INIT_FILE("ascii_font.mem")
    ) dut (
        .AUD_PWM(audio_pwm), .AUD_SD(audio_sd),
        .CLK100MHZ(CLK100MHZ),
        .BTNC(BTNC),
        .BTNU(1'b0),

        .SW(SW),
        .LED(LED),

        .PS2_CLK(PS2_CLK),
        .PS2_DATA(PS2_DATA),
        .UART_TXD_IN(UART_RXD_OUT), // 测试平台的串行回环连接
        .UART_RXD_OUT(UART_RXD_OUT),
        .UART_CTS(UART_CTS),

        .VGA_R(VGA_R),
        .VGA_G(VGA_G),
        .VGA_B(VGA_B),
        .VGA_HS(VGA_HS),
        .VGA_VS(VGA_VS)
    );

    integer checks = 0;
    integer errors = 0;

    integer program_words = 0;
    integer stop_pc = 0;
    integer loop_pc = 0;
    integer branch_pc = 0;

    integer commits = 0;
    integer requests = 0;
    integer responses = 0;
    integer bus_errors = 0;

    integer timeout_cycles = 0;
    integer font_file;

    reg [7:0] targets_seen = 8'b0;
    reg [31:0] first_timer;
    reg [31:0] second_timer;

    task automatic check(
        input logic condition,
        input string message
    );
        begin
            checks = checks + 1;

            if (condition !== 1'b1) begin
                errors = errors + 1;
                $display("FAIL at %0t: %s", $time, message);
            end
        end
    endtask

    // ------------------------------------------------------------------------
    // RV32I 指令编码。
    // 不依赖外部汇编器，不包含乘除法或压缩指令。
    // ------------------------------------------------------------------------
    function automatic [31:0] enc_i(
        input integer imm,
        input integer rs1,
        input integer funct3,
        input integer rd,
        input logic [6:0] opcode
    );
        enc_i = {
            imm[11:0],
            rs1[4:0],
            funct3[2:0],
            rd[4:0],
            opcode
        };
    endfunction

    function automatic [31:0] enc_s(
        input integer imm,
        input integer rs2,
        input integer rs1,
        input integer funct3
    );
        enc_s = {
            imm[11:5],
            rs2[4:0],
            rs1[4:0],
            funct3[2:0],
            imm[4:0],
            7'b0100011
        };
    endfunction

    function automatic [31:0] enc_b(
        input integer offset,
        input integer rs2,
        input integer rs1,
        input integer funct3
    );
        enc_b = {
            offset[12],
            offset[10:5],
            rs2[4:0],
            rs1[4:0],
            funct3[2:0],
            offset[4:1],
            offset[11],
            7'b1100011
        };
    endfunction

    function automatic [31:0] enc_add(
        input integer rd,
        input integer rs1,
        input integer rs2
    );
        enc_add = {
            7'b0000000,
            rs2[4:0],
            rs1[4:0],
            3'b000,
            rd[4:0],
            7'b0110011
        };
    endfunction

    task automatic emit(input logic [31:0] instruction);
        begin
            dut.u_instruction_mem.ram[program_words] =
                instruction;

            program_words = program_words + 1;
        end
    endtask

    // 装入任意 32 位常量。
    // LUI 的高位需要补偿 ADDI 的 12 位符号扩展。
    task automatic load_constant(
        input integer rd,
        input logic [31:0] value
    );
        reg [31:0] rounded;
        begin
            rounded = value + 32'h00000800;

            emit({
                rounded[31:12],
                rd[4:0],
                7'b0110111
            });

            emit(enc_i(
                value[11:0], rd, 0, rd, 7'b0010011
            ));
        end
    endtask

    task automatic addi(
        input integer rd,
        input integer rs1,
        input integer imm
    );
        emit(enc_i(imm, rs1, 0, rd, 7'b0010011));
    endtask

    task automatic load_mem(
        input integer rd,
        input integer rs1,
        input integer offset,
        input integer funct3
    );
        emit(enc_i(
            offset, rs1, funct3, rd, 7'b0000011
        ));
    endtask

    task automatic store_mem(
        input integer rs2,
        input integer rs1,
        input integer offset,
        input integer funct3
    );
        emit(enc_s(offset, rs2, rs1, funct3));
    endtask

    // ------------------------------------------------------------------------
    // PS/2 发送端：每位 20 us。
    // 接收器在 PS2_CLK 下降沿采样，先稳定数据再产生下降沿。
    // ------------------------------------------------------------------------
    task automatic send_ps2_bit(input logic value);
        begin
            PS2_CLK  = 1'b1;
            PS2_DATA = value;

            #10_000;
            PS2_CLK = 1'b0;

            #10_000;
            PS2_CLK = 1'b1;
        end
    endtask

    task automatic send_ps2_byte(input logic [7:0] value);
        integer bit_index;
        reg parity;
        begin
            // 包含数据和校验位后的 1 的个数应为奇数。
            parity = ~(^value);

            send_ps2_bit(1'b0);

            for (bit_index = 0; bit_index < 8;
                 bit_index = bit_index + 1)
                send_ps2_bit(value[bit_index]);

            send_ps2_bit(parity);
            send_ps2_bit(1'b1);

            PS2_CLK  = 1'b1;
            PS2_DATA = 1'b1;

            #20_000;
        end
    endtask

    // ------------------------------------------------------------------------
    // 总线观察：只统计真实握手，不主动驱动 CPU 或外设接口。
    // ------------------------------------------------------------------------
    always @(posedge dut.sys_clk) begin
        if (dut.sys_reset) begin
            commits     <= 0;
            requests    <= 0;
            responses   <= 0;
            bus_errors  <= 0;
            targets_seen <= 8'b0;
        end
        else begin
            if (dut.cpu_commit_valid)
                commits <= commits + 1;

            if (dut.cpu_req_valid && dut.cpu_req_ready)
                requests <= requests + 1;

            if (dut.cpu_rsp_valid && dut.cpu_rsp_ready) begin
                responses <= responses + 1;

                if (dut.cpu_rsp_error)
                    bus_errors <= bus_errors + 1;
            end

            targets_seen <= targets_seen |
                (dut.dev_req_valid & dut.dev_req_ready);
        end
    end

    // ------------------------------------------------------------------------
    // 构造测试程序。
    //
    // 固定用途寄存器：
    //   x1：RAM
    //   x2：GPIO
    //   x3：字符显存
    //   x4：显示寄存器
    //   x5：键盘
    //   x6：定时器
    // ------------------------------------------------------------------------
    initial begin
        // 避开各存储器模块 time 0 的初始化。
        #1;

        font_file = $fopen("ascii_font.mem", "r");

        if (font_file == 0)
            $fatal(1, "ascii_font.mem not found");

        $fclose(font_file);

        load_constant(1, 32'h00100000);
        load_constant(2, 32'h00400000);
        load_constant(3, 32'h00200000);
        load_constant(4, 32'h00210000);
        load_constant(5, 32'h00300000);
        load_constant(6, 32'h00500000);

        // UART：CPU 写发送 FIFO，经真实串行 TX/RX 回环后再读取。
        // RXDATA 是读取并弹出，需先轮询 STATUS bit0。
        load_constant(14, 32'h00600000);
        addi(8, 0, 8'h5A);
        store_mem(8, 14, 0, 2);
        loop_pc = program_words * 4;
        load_mem(10, 14, 8, 2);
        emit(enc_i(1, 10, 7, 10, 7'b0010011)); // ANDI x10,x10,1
        branch_pc = program_words * 4;
        emit(enc_b(loop_pc - branch_pc, 0, 10, 0));
        load_mem(10, 14, 4, 2);
        store_mem(10, 1, 56, 2);
        load_mem(10, 14, 20, 2);
        store_mem(10, 1, 60, 2);

        // GPIO：开关 -> RAM，同时开关 -> LED。
        load_mem (7, 2, 0, 2);
        store_mem(7, 1, 0, 2);
        store_mem(7, 2, 4, 2);

        // RAM：11223344 -> 1122FF44 -> 0123FF44。
        load_constant(8, 32'h11223344);
        store_mem(8, 1, 64, 2);

        addi(9, 0, -1);
        store_mem(9, 1, 65, 0);

        addi(9, 0, 16'h0123);
        store_mem(9, 1, 66, 1);

        load_mem (10, 1, 64, 2);
        store_mem(10, 1, 4, 2);

        load_mem (10, 1, 65, 0);
        store_mem(10, 1, 8, 2);

        load_mem (10, 1, 65, 4);
        store_mem(10, 1, 12, 2);

        load_mem (10, 1, 66, 1);
        store_mem(10, 1, 16, 2);

        // 程序 ROM 数据端口：常量位于 0x00000F00。
        load_constant(11, 32'h00000F00);
        load_mem (10, 11, 0, 2);
        store_mem(10, 1, 20, 2);

        // 显存首四个字符："OK> "，小端字节顺序。
        load_constant(8, 32'h203E4B4F);
        store_mem(8, 3, 0, 2);
        load_mem (10, 3, 0, 2);
        store_mem(10, 1, 24, 2);

        // 独立属性区：全字写入，再单字节修改第二个字符颜色。
        load_constant(15,32'h00202000);
        load_constant(8,32'h07070602);
        store_mem(8,15,0,2);
        load_mem(10,15,0,2);
        store_mem(10,1,80,2);
        addi(8,0,3);
        store_mem(8,15,1,0);
        load_mem(10,15,0,2);
        store_mem(10,1,84,2);

        // 显示寄存器：起始物理行 63，光标第 2 行、第 70 列。
        addi(8, 0, 63);
        store_mem(8, 4, 0, 2);

        addi(8, 0, 2);
        store_mem(8, 4, 4, 2);

        addi(8, 0, 70);
        store_mem(8, 4, 8, 2);

        // 光标显示开启，闪烁关闭。
        addi(8, 0, 1);
        store_mem(8, 4, 12, 2);

        load_mem (10, 4, 0, 2);
        store_mem(10, 1, 28, 2);

        // 两次读取真实微秒定时器，中间执行延时循环。
        load_mem (10, 6, 0, 2);
        store_mem(10, 1, 32, 2);

        addi(10, 0, 100);

        loop_pc = program_words * 4;
        addi(10, 10, -1);

        branch_pc = program_words * 4;
        emit(enc_b(loop_pc - branch_pc, 0, 10, 1));

        load_mem (10, 6, 0, 2);
        store_mem(10, 1, 36, 2);

        // 轮询键盘 tail，等待测试平台发来的第一个字节。
        loop_pc = program_words * 4;
        load_mem(10, 5, 4, 2);

        branch_pc = program_words * 4;
        emit(enc_b(loop_pc - branch_pc, 0, 10, 0));

        // FIFO 第 0 项地址为键盘基址 + 0x100。
        load_mem (10, 5, 256, 2);
        store_mem(10, 1, 40, 2);

        // 消费一项：head 从 0 更新为 1。
        addi(10, 0, 1);
        store_mem(10, 5, 0, 2);

        load_mem (10, 5, 12, 2);
        store_mem(10, 1, 44, 2);

        // 求和 10+9+...+1，检查真实存储器连接下的循环和数据相关。
        addi(10, 0, 10);
        addi(11, 0, 0);

        loop_pc = program_words * 4;
        emit(enc_add(11, 11, 10));
        addi(10, 10, -1);

        branch_pc = program_words * 4;
        emit(enc_b(loop_pc - branch_pc, 0, 10, 1));

        store_mem(11, 1, 48, 2);

        load_constant(8, 32'h600DCAFE);
        store_mem(8, 1, 52, 2);

        stop_pc = program_words * 4;
        emit(32'h00100073);  // EBREAK：预期停止点。

        // 更年轻的指令不得在 EBREAK 后产生 LED 写入。
        store_mem(0, 2, 4, 2);
        emit(32'h0000006F);  // JAL x0, 0。

        if (program_words * 4 >= 32'h00000F00)
            $fatal(1, "Test program overlaps ROM constant");

        dut.u_instruction_mem.ram[32'h00000F00 >> 2] =
            32'hDEADBEEF;

        $display(
            "Loaded %0d program words; EBREAK PC=%08h",
            program_words, stop_pc
        );
    end

    // ------------------------------------------------------------------------
    // 外部键盘输入。
    // 等系统真正退出启动复位后再发送，防止接收状态被复位清除。
    // ------------------------------------------------------------------------
    initial begin
        wait (dut.sys_reset === 1'b0);
        #500_000;

        $display("Sending PS/2 byte 1C");
        send_ps2_byte(8'h1C);
    end

    // ------------------------------------------------------------------------
    // 等待 CPU 停止并核对结果。
    // ------------------------------------------------------------------------
    initial begin
        wait (dut.sys_reset === 1'b0);

        $display("CASE: CPU running through real system");

        timeout_cycles = 0;

        while ((dut.cpu_halted !== 1'b1) &&
               (timeout_cycles < 250000)) begin
            @(posedge dut.sys_clk);
            #1;
            timeout_cycles = timeout_cycles + 1;
        end

        check(
            dut.cpu_halted === 1'b1,
            "CPU must halt within 10 ms after startup reset"
        );

        if (dut.cpu_halted !== 1'b1)
            $fatal(1, "CPU timeout");

        // 继续观察几拍，确认停止后没有更年轻的副作用。
        repeat (10) @(posedge dut.sys_clk);
        #1;

        check(
            dut.cpu_fault_cause === 4'd5,
            "CPU must stop because of EBREAK"
        );

        check(
            dut.cpu_fault_pc === stop_pc,
            "CPU must stop at the expected EBREAK PC"
        );

        check(
            dut.u_data_mem.ram[0] === 32'h0000A55A,
            "CPU must read switches through GPIO"
        );

        check(
            LED === 16'hA55A,
            "LED must keep GPIO value; younger store must not execute"
        );

        check(
            dut.u_data_mem.ram[16] === 32'h0123FF44,
            "RAM byte and halfword stores must preserve other bytes"
        );

        check(
            dut.u_data_mem.ram[1] === 32'h0123FF44,
            "LW must read the mixed RAM word"
        );

        check(
            dut.u_data_mem.ram[2] === 32'hFFFFFFFF,
            "LB must sign extend FF"
        );

        check(
            dut.u_data_mem.ram[3] === 32'h000000FF,
            "LBU must zero extend FF"
        );

        check(
            dut.u_data_mem.ram[4] === 32'h00000123,
            "LH must read the stored halfword"
        );

        check(
            dut.u_data_mem.ram[5] === 32'hDEADBEEF,
            "CPU data load must reach program ROM"
        );

        check(
            dut.u_data_mem.ram[6] === 32'h203E4B4F,
            "CPU must read back character VRAM"
        );

        check(
            dut.u_text_vram.ram[0] === 32'h203E4B4F,
            "Character VRAM must contain OK prompt"
        );

        check(
            dut.u_data_mem.ram[7] === 32'd63,
            "CPU must read back display top row"
        );

        check(
            dut.top_row === 6'd63,
            "Display top row output must update"
        );

        check(
            dut.cursor_row === 5'd2,
            "Cursor row must update"
        );

        check(
            dut.cursor_col === 7'd70,
            "Cursor column must accept end-of-line position"
        );

        check(
            (dut.cursor_enable === 1'b1) &&
            (dut.cursor_blink === 1'b0),
            "Cursor control outputs must update"
        );

        first_timer  = dut.u_data_mem.ram[8];
        second_timer = dut.u_data_mem.ram[9];

        check(
            (first_timer !== 32'bx) &&
            (second_timer !== 32'bx) &&
            (second_timer > first_timer),
            "Microsecond timer must advance during CPU loop"
        );

        check(
            dut.u_data_mem.ram[10] === 32'h0000001C,
            "CPU must receive the PS/2 byte through keyboard FIFO"
        );

        check(
            dut.u_data_mem.ram[11] === 32'h00000001,
            "Keyboard must be empty without error after consumption"
        );

        check(
            dut.u_data_mem.ram[12] === 32'd55,
            "CPU loop must calculate 1 through 10 sum"
        );

        check(
            dut.u_data_mem.ram[13] === 32'h600DCAFE,
            "CPU must write completion marker before EBREAK"
        );

        check(dut.u_data_mem.ram[14] === 32'h0000005A,
              "CPU UART transmit/receive loopback");
        check(dut.u_data_mem.ram[15] === 32'd115200,
              "CPU UART baud register");
        check(UART_CTS === 1'b0, "USB-UART bridge enabled");
        check(dut.u_data_mem.ram[20]===32'h07070602,
              "CPU word access to attribute plane");
        check(dut.u_data_mem.ram[21]===32'h07070302,
              "CPU byte access updates exactly one attribute");
        check(dut.u_text_vram.attr_ram[0]===32'h07070302,
              "Top-level attribute storage and CPU readback agree");

        check(
            targets_seen === 8'b11111111,
            "CPU must access all eight interconnect targets"
        );

        check(
            bus_errors == 0,
            "Normal test program must not receive data bus errors"
        );

        check(
            requests == responses,
            "All accepted CPU data requests must have responses"
        );

        $display("----------------------------------------");
        $display("Commits: %0d", commits);
        $display(
            "Data requests: %0d Responses: %0d",
            requests, responses
        );
        $display("Targets seen: %08b", targets_seen);
        $display(
            "Timer: %0d -> %0d us",
            first_timer, second_timer
        );
        $display("Checks: %0d Errors: %0d", checks, errors);

        if (errors == 0)
            $display("RESULT: PASS");
        else
            $display("RESULT: FAIL");

        $finish;
    end

    initial begin
        #30_000_000;
        $fatal(1, "Whole-system watchdog timeout: 30 ms");
    end

endmodule