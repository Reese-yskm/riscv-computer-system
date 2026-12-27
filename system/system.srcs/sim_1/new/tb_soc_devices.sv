// 仿真模块 | tb_soc_devices.sv | 验证外设访问
`timescale 1ns / 1ps

// ============================================================
// 互连、存储器和外设集成自检
//
// 测试平台代替 CPU 发出总线访问，实际连接：
// 0：instruction_mem 的数据读端口
// 1：data_mem
// 2：text_vram
// 3：display_regs
// 4：keyboard_device，包含真实 PS/2 字节接收模块
// 5：gpio_device
// 6：timer_device
//
// 检查：
// 地址路由、非法访问、响应等待期间的数据稳定。
// 数据 RAM 的整字及部分字节写入。
// 显存 CPU 端口与显示读端口。
// 显示寄存器边界和访问权限。
// GPIO 同步输入、LED 输出。
// 定时器增长和只读权限。
// PS/2 接收、原始前缀、循环缓冲区回绕、满和溢出。
// PS/2 奇校验错误、停止位错误及帧超时。
// 系统复位后的外设状态和 RAM 内容保留。
// ============================================================

module tb_soc_devices;

    reg clk = 1'b0;
    reg reset = 1'b1;

    always #10 clk = ~clk; // 50 MHz

    localparam [31:0] IMEM    = 32'h0000_0000;
    localparam [31:0] DMEM    = 32'h0010_0000;
    localparam [31:0] VRAM    = 32'h0020_0000;
    localparam [31:0] DISPLAY = 32'h0021_0000;
    localparam [31:0] KBD     = 32'h0030_0000;
    localparam [31:0] GPIO    = 32'h0040_0000;
    localparam [31:0] TIMER   = 32'h0050_0000;

    // ========================================================
    // CPU 侧总线，由测试平台驱动
    // ========================================================

    reg         cpu_req_valid = 1'b0;
    wire        cpu_req_ready;
    reg  [31:0] cpu_req_addr = 32'd0;
    reg         cpu_req_write = 1'b0;
    reg  [31:0] cpu_req_wdata = 32'd0;
    reg  [3:0]  cpu_req_wstrb = 4'd0;

    wire        cpu_rsp_valid;
    reg         cpu_rsp_ready = 1'b0;
    wire [31:0] cpu_rsp_rdata;
    wire        cpu_rsp_error;

    wire [8:0]   dev_req_valid;
    wire [8:0]   dev_req_ready;
    wire [287:0] dev_req_addr;
    wire [8:0]   dev_req_write;
    wire [287:0] dev_req_wdata;
    wire [35:0]  dev_req_wstrb;

    wire [8:0]   dev_rsp_valid;
    wire [8:0]   dev_rsp_ready;
    wire [287:0] dev_rsp_rdata;
    wire [8:0]   dev_rsp_error;

    // 此平台回归原八路外设，图形目标另在 tb_gpu_device 覆盖。
    assign dev_req_ready[8]=1'b0;
    assign dev_rsp_valid[8]=1'b0;
    assign dev_rsp_error[8]=1'b0;
    assign dev_rsp_rdata[287:256]=32'd0;
    soc_interconnect #(.SLAVE_ENABLE(9'h0ff)) dut (
        .loader_write_enable(1'b0),
        .clk   (clk),
        .reset (reset),

        .cpu_req_valid (cpu_req_valid),
        .cpu_req_ready (cpu_req_ready),
        .cpu_req_addr  (cpu_req_addr),
        .cpu_req_write (cpu_req_write),
        .cpu_req_wdata (cpu_req_wdata),
        .cpu_req_wstrb (cpu_req_wstrb),

        .cpu_rsp_valid (cpu_rsp_valid),
        .cpu_rsp_ready (cpu_rsp_ready),
        .cpu_rsp_rdata (cpu_rsp_rdata),
        .cpu_rsp_error (cpu_rsp_error),

        .dev_req_valid (dev_req_valid),
        .dev_req_ready (dev_req_ready),
        .dev_req_addr  (dev_req_addr),
        .dev_req_write (dev_req_write),
        .dev_req_wdata (dev_req_wdata),
        .dev_req_wstrb (dev_req_wstrb),

        .dev_rsp_valid (dev_rsp_valid),
        .dev_rsp_ready (dev_rsp_ready),
        .dev_rsp_rdata (dev_rsp_rdata),
        .dev_rsp_error (dev_rsp_error)
    );

    // ========================================================
    // 0 号目标：实际程序存储器
    // 本测试不使用 CPU 取指端口。
    // INIT_FILE 为空，内容按模块默认初始化为 NOP。
    // ========================================================

    instruction_mem #(
        .INIT_FILE ("")
    ) u_instruction_mem (
        .clk   (clk),
        .reset (reset),
        .loader_write_enable(1'b0),

        .if_req_valid (1'b0),
        .if_req_ready (),
        .if_req_addr  (32'd0),

        .if_rsp_valid (),
        .if_rsp_ready (1'b1),
        .if_rsp_rdata (),
        .if_rsp_error (),

        .data_req_valid (dev_req_valid[0]),
        .data_req_ready (dev_req_ready[0]),
        .data_req_addr  (dev_req_addr[0*32 +: 32]),
        .data_req_write (dev_req_write[0]),
        .data_req_wdata (dev_req_wdata[0*32 +: 32]),
        .data_req_wstrb (dev_req_wstrb[0*4 +: 4]),

        .data_rsp_valid (dev_rsp_valid[0]),
        .data_rsp_ready (dev_rsp_ready[0]),
        .data_rsp_rdata (dev_rsp_rdata[0*32 +: 32]),
        .data_rsp_error (dev_rsp_error[0])
    );

    // 用宏减少七组相同端口连接的重复。
    // n 是 soc_interconnect 的目标编号。
`define CONNECT_BUS(n) \
    .clk       (clk), \
    .reset     (reset), \
    .req_valid (dev_req_valid[n]), \
    .req_ready (dev_req_ready[n]), \
    .req_addr  (dev_req_addr[(n)*32 +: 32]), \
    .req_write (dev_req_write[n]), \
    .req_wdata (dev_req_wdata[(n)*32 +: 32]), \
    .req_wstrb (dev_req_wstrb[(n)*4 +: 4]), \
    .rsp_valid (dev_rsp_valid[n]), \
    .rsp_ready (dev_rsp_ready[n]), \
    .rsp_rdata (dev_rsp_rdata[(n)*32 +: 32]), \
    .rsp_error (dev_rsp_error[n])

    // ========================================================
    // 1 号目标：实际数据 RAM
    // ========================================================

    data_mem u_data_mem (
        `CONNECT_BUS(1)
    );

    // ========================================================
    // 2 号目标：实际字符显存
    // 测试平台直接驱动显示读地址。
    // ========================================================

    reg  [12:0] char_addr = 13'd0;
    wire [7:0]  char_attr;
    wire [7:0]  char_data;

    text_vram u_text_vram (
        `CONNECT_BUS(2),
        .char_addr (char_addr),
        .char_attr (char_attr),
        .char_data (char_data)
    );

    // ========================================================
    // 3 号目标：显示控制寄存器
    // ========================================================

    wire [5:0] top_row;
    wire [4:0] cursor_row;
    wire [6:0] cursor_col;
    wire       cursor_enable;
    wire       cursor_blink;

    display_regs u_display_regs (
        `CONNECT_BUS(3),
        .top_row       (top_row),
        .cursor_row    (cursor_row),
        .cursor_col    (cursor_col),
        .cursor_enable (cursor_enable),
        .cursor_blink  (cursor_blink)
    );

    // ========================================================
    // 4 号目标：真实键盘接收和缓冲区
    // ========================================================

    reg ps2_clk = 1'b1;
    reg ps2_data = 1'b1;

    keyboard_device u_keyboard_device (
        `CONNECT_BUS(4),
        .ps2_clk  (ps2_clk),
        .ps2_data (ps2_data)
    );

    // ========================================================
    // 5 号目标：GPIO
    // ========================================================

    reg  [15:0] switches = 16'd0;
    wire [15:0] leds;

    gpio_device u_gpio_device (
        .accel_xy(32'd0), .accel_sequence(32'd0),
        .beep_busy(1'b0),.beep_start(),
        `CONNECT_BUS(5),
        .switches (switches),
        .leds     (leds)
    );

    // ========================================================
    // 6 号目标：实际微秒定时器
    // ========================================================

    timer_device u_timer_device (
        `CONNECT_BUS(6)
    );

    // 7 号目标：UART。串行接收输入保持空闲高电平。
    wire uart_serial_out;
    uart_device u_uart_device (
        .key_switches(8'h01), .key_button(1'b0),
        `CONNECT_BUS(7),
        .uart_rx (1'b1),
        .uart_tx (uart_serial_out)
    );

`undef CONNECT_BUS

    // ========================================================
    // 检查与转发次数统计
    // ========================================================

    integer checks = 0;
    integer errors = 0;
    integer forwarded = 0;
    integer k;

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

    always @(posedge clk) begin
        if (reset) begin
            forwarded = 0;
        end
        else begin
            // 请求最多只能发给一个目标。
            check(
                (dev_req_valid &
                 (dev_req_valid - 9'd1)) == 9'd0,
                "Device request must be one-hot or zero"
            );

            for (k = 0; k < 9; k = k + 1) begin
                if (dev_req_valid[k] && dev_req_ready[k])
                    forwarded = forwarded + 1;
            end
        end
    end

    // ========================================================
    // CPU 侧访问任务
    //
    // 每次故意延迟接收响应，检查返回值是否保持稳定。
    // 请求交付后改变 CPU 输入，检查互连是否保存了请求。
    // ========================================================

    task automatic access_bus(
        input logic write_enable,
        input [31:0] address,
        input [31:0] write_data,
        input [3:0] byte_enable,
        input logic expected_error,
        output logic [31:0] read_data
    );
        reg [31:0] held_data;
        reg held_error;
        begin
            @(negedge clk);

            cpu_req_valid = 1'b1;
            cpu_req_addr  = address;
            cpu_req_write = write_enable;
            cpu_req_wdata = write_data;
            cpu_req_wstrb = byte_enable;
            cpu_rsp_ready = 1'b0;

            do begin
                @(posedge clk);
            end while (!cpu_req_ready);

            @(negedge clk);

            cpu_req_valid = 1'b0;

            // 后续目标必须看到此前保存的请求，而不是这些值。
            cpu_req_addr  = 32'hFFFF_FFFC;
            cpu_req_write = !write_enable;
            cpu_req_wdata = 32'hDEAD_BEEF;
            cpu_req_wstrb = 4'b0101;

            while (!cpu_rsp_valid)
                @(negedge clk);

            held_data  = cpu_rsp_rdata;
            held_error = cpu_rsp_error;
            read_data  = cpu_rsp_rdata;

            check(
                cpu_rsp_error === expected_error,
                $sformatf("Response error at address %08x", address)
            );

            repeat (3) begin
                check(
                    cpu_rsp_valid &&
                    cpu_rsp_rdata === held_data &&
                    cpu_rsp_error === held_error,
                    "Response must remain stable while waiting"
                );

                check(
                    cpu_req_ready === 1'b0,
                    "Must not accept another request before response"
                );

                @(negedge clk);
            end

            cpu_rsp_ready = 1'b1;

            @(posedge clk);
            @(negedge clk);

            cpu_rsp_ready = 1'b0;

            check(
                cpu_req_ready === 1'b1,
                "Interconnect must return to idle"
            );
        end
    endtask

    task automatic read_expect(
        input [31:0] address,
        input [31:0] expected_data
    );
        reg [31:0] value;
        begin
            access_bus(0, address, 0, 0, 0, value);

            check(
                value === expected_data,
                $sformatf(
                    "Read %08x expected=%08x actual=%08x",
                    address, expected_data, value
                )
            );
        end
    endtask

    task automatic write_expect(
        input [31:0] address,
        input [31:0] value,
        input [3:0] mask,
        input logic expected_error
    );
        reg [31:0] unused_data;
        begin
            access_bus(
                1, address, value, mask,
                expected_error, unused_data
            );
        end
    endtask

    task automatic local_error(
        input logic write_enable,
        input [31:0] address
    );
        integer before_count;
        reg [31:0] value;
        begin
            before_count = forwarded;

            access_bus(
                write_enable, address, 32'h1234_5678,
                4'b1111, 1, value
            );

            check(
                forwarded == before_count,
                "Local error must not reach any device"
            );

            check(value === 32'd0,
                  "Local error response data must be zero");
        end
    endtask

    task automatic check_character(
        input [12:0] address,
        input [7:0] expected_character
    );
        begin
            @(negedge clk);
            char_addr = address;

            @(posedge clk);
            #1;

            check(
                char_data === expected_character,
                $sformatf(
                    "Display read at %0d expected=%02x actual=%02x",
                    address, expected_character, char_data
                )
            );
        end
    endtask

    // ========================================================
    // PS/2 发送模型
    // 每位 20 us，数据先稳定，再产生下降沿。
    // ========================================================

    task automatic send_ps2_bit(input logic value);
        begin
            ps2_data = value;
            #10_000;
            ps2_clk = 1'b0;
            #10_000;
            ps2_clk = 1'b1;
        end
    endtask

    task automatic send_ps2_byte(
        input [7:0] value,
        input logic bad_parity,
        input logic bad_stop
    );
        integer bit_number;
        reg parity;
        begin
            parity = (~^value) ^ bad_parity;

            send_ps2_bit(1'b0);

            for (bit_number = 0; bit_number < 8;
                 bit_number = bit_number + 1)
                send_ps2_bit(value[bit_number]);

            send_ps2_bit(parity);
            send_ps2_bit(!bad_stop);

            ps2_data = 1'b1;

            repeat (12)
                @(posedge clk);

            @(negedge clk);
        end
    endtask

    // ========================================================
    // 主测试
    // ========================================================

    reg [31:0] value;
    reg [31:0] time_before;
    reg [31:0] time_after;
    integer i;

    initial begin
        repeat (6)
            @(negedge clk);

        reset = 1'b0;

        $display("CASE: ROM and address decoding");

        read_expect(IMEM, 32'h0000_0013);
        read_expect(32'h0000_FFFC, 32'h0000_0013);

        local_error(1, IMEM);
        local_error(0, 32'h0001_0000);
        local_error(0, 32'h0070_0000); // 尚未定义区域
        read_expect(32'h0060_0008, 32'd6); // RX 空、TX 可写且空闲
        read_expect(32'h0060_0014, 32'd115200);
        local_error(0, 32'h3000_0000); // Flash 尚未实现
        local_error(0, 32'h8000_0000); // DDR 尚未实现
        local_error(0, 32'hFFFF_FFFC);

        $display("CASE: data RAM and byte enables");

        write_expect(DMEM, 32'hAABB_CCDD, 4'b1111, 0);
        read_expect(DMEM, 32'hAABB_CCDD);

        write_expect(DMEM, 32'h0000_1100, 4'b0010, 0);
        read_expect(DMEM, 32'hAABB_11DD);

        write_expect(DMEM, 32'h2233_0000, 4'b1100, 0);
        read_expect(DMEM, 32'h2233_11DD);

        write_expect(DMEM, 32'hFFFF_FFFF, 4'b0000, 0);
        read_expect(DMEM, 32'h2233_11DD);

        write_expect(32'h0011_FFFC, 32'hDEAD_BEEF, 4'b1111, 0);
        read_expect(32'h0011_FFFC, 32'hDEAD_BEEF);

        local_error(0, 32'h0012_0000);
        local_error(1, DMEM + 1);

        $display("CASE: character VRAM");

        read_expect(VRAM, 32'h2020_2020);

        // 小端排列，四个字符分别为 A、B、C、D。
        write_expect(VRAM, 32'h4443_4241, 4'b1111, 0);

        check_character(0, 8'h41);
        check_character(1, 8'h42);
        check_character(2, 8'h43);
        check_character(3, 8'h44);

        write_expect(VRAM, 32'h005A_0000, 4'b0100, 0);
        read_expect(VRAM, 32'h445A_4241);
        check_character(2, 8'h5A);

        write_expect(32'h0020_1FFC, 32'h3938_3736, 4'b1111, 0);
        read_expect(32'h0020_1FFC, 32'h3938_3736);
        check_character(13'd8191, 8'h39);

        read_expect(32'h0020_2000, 32'h0707_0707);
        write_expect(32'h0020_2000, 32'h0603_0201, 4'b1111, 0);
        read_expect(32'h0020_2000, 32'h0603_0201);
        read_expect(VRAM, 32'h445A_4241);
        write_expect(32'h0020_2000, 32'h0000_0500, 4'b0010, 0);
        read_expect(32'h0020_2000, 32'h0603_0501);
        write_expect(VRAM, 32'h0000_4200, 4'b0010, 0);
        read_expect(32'h0020_2000, 32'h0603_0701);
        check_character(0,8'h41);
        check(char_attr===8'h01,"Display attribute matches character index");
        check_character(1,8'h42);
        check(char_attr===8'h07,"Character byte write resets only its own attribute");
        local_error(0, 32'h0020_4000);

        $display("CASE: display registers");

        read_expect(DISPLAY + 0, 0);
        read_expect(DISPLAY + 4, 0);
        read_expect(DISPLAY + 8, 0);
        read_expect(DISPLAY + 12, 3);

        write_expect(DISPLAY + 0, 63, 4'b1111, 0);
        write_expect(DISPLAY + 4, 29, 4'b1111, 0);
        write_expect(DISPLAY + 8, 70, 4'b1111, 0);
        write_expect(DISPLAY + 12, 1, 4'b1111, 0);

        check(top_row === 6'd63, "Display top row");
        check(cursor_row === 5'd29, "Display cursor row");
        check(cursor_col === 7'd70, "Display cursor column");
        check(cursor_enable && !cursor_blink, "Steady cursor control");

        write_expect(DISPLAY + 0, 64, 4'b1111, 1);
        write_expect(DISPLAY + 4, 30, 4'b1111, 1);
        write_expect(DISPLAY + 8, 71, 4'b1111, 1);
        write_expect(DISPLAY + 8, 0, 4'b0001, 1);

        read_expect(DISPLAY + 0, 63);
        read_expect(DISPLAY + 4, 29);
        read_expect(DISPLAY + 8, 70);

        access_bus(0, DISPLAY + 16, 0, 0, 1, value);

        write_expect(DISPLAY + 12, 32'hFFFF_FFFF, 4'b1111, 0);
        read_expect(DISPLAY + 12, 3);

        $display("CASE: GPIO");

        switches = 16'hA55A;

        repeat (4)
            @(posedge clk);

        read_expect(GPIO, 32'h0000_A55A);

        write_expect(GPIO + 4, 32'hFFFF_1234, 4'b1111, 0);
        read_expect(GPIO + 4, 32'h0000_1234);
        check(leds === 16'h1234, "LED physical output");

        write_expect(GPIO, 0, 4'b1111, 1);
        write_expect(GPIO + 4, 0, 4'b0011, 1);
        read_expect(GPIO + 4, 32'h0000_1234);

        read_expect(GPIO + 8, 2);
        write_expect(GPIO + 8, 1, 4'b1111, 0);
        write_expect(GPIO + 8, 5, 4'b1111, 0);
        check(u_gpio_device.beep_sound == 3'd2, "GPIO retains the requested victory effect");
        read_expect(GPIO + 4, 32'h0000_1234); // 音效触发不改变 LED。
        write_expect(GPIO + 8, 1, 4'b0011, 1);
        read_expect(GPIO + 12, 0);
        read_expect(GPIO + 16, 0);
        access_bus(0, GPIO + 20, 0, 0, 1, value);

        $display("CASE: microsecond timer");

        access_bus(0, TIMER, 0, 0, 0, time_before);

        #2_000;

        access_bus(0, TIMER, 0, 0, 0, time_after);

        check(
            time_after >= time_before + 2,
            "Timer must advance with elapsed time"
        );

        read_expect(TIMER + 4, 0);
        write_expect(TIMER, 0, 4'b1111, 1);
        access_bus(0, TIMER + 8, 0, 0, 1, value);

        $display("CASE: keyboard reception and prefixes");

        read_expect(KBD + 0, 0);
        read_expect(KBD + 4, 0);
        read_expect(KBD + 8, 0);
        read_expect(KBD + 12, 1);

        send_ps2_byte(8'h1C, 0, 0);

        read_expect(KBD + 4, 1);
        read_expect(KBD + 32'h100, 32'h1C);

        // 再次读取不能自动消费。
        read_expect(KBD + 32'h100, 32'h1C);
        read_expect(KBD + 0, 0);

        write_expect(KBD, 1, 4'b1111, 0);
        read_expect(KBD + 12, 1);

        send_ps2_byte(8'hE0, 0, 0);
        send_ps2_byte(8'hF0, 0, 0);
        send_ps2_byte(8'h75, 0, 0);

        read_expect(KBD + 4, 4);
        read_expect(KBD + 32'h104, 32'hE0);
        read_expect(KBD + 32'h108, 32'hF0);
        read_expect(KBD + 32'h10C, 32'h75);

        write_expect(KBD, 4, 4'b1111, 0);
        read_expect(KBD + 12, 1);

        // 空队列不能凭空消费一个字节。
        write_expect(KBD, 5, 4'b1111, 1);
        read_expect(KBD, 4);

        write_expect(KBD + 4, 0, 4'b1111, 1);
        write_expect(KBD + 32'h100, 0, 4'b1111, 1);

        $display("CASE: keyboard wraparound, full and overflow");

        // head、tail 均为 4，写入 31 个字节后 tail 回绕为 3。
        for (i = 0; i < 31; i = i + 1)
            send_ps2_byte(8'h40 + i, 0, 0);

        read_expect(KBD, 4);
        read_expect(KBD + 4, 3);
        read_expect(KBD + 12, 2);
        read_expect(KBD + 32'h110, 32'h40);

        // 满队列再收到字节：不覆盖旧数据，记录溢出。
        send_ps2_byte(8'hAA, 0, 0);

        read_expect(KBD + 4, 3);
        read_expect(KBD + 8, 1);
        read_expect(KBD + 12, 10);
        read_expect(KBD + 32'h110, 32'h40);

        // 一次消费五项，再写入五项，重新达到满状态。
        write_expect(KBD, 9, 4'b1111, 0);

        for (i = 0; i < 5; i = i + 1)
            send_ps2_byte(8'h90 + i, 0, 0);

        read_expect(KBD + 4, 8);
        read_expect(KBD + 12, 10);

        // head 从 9 前移 31 项到 8，消费全部有效内容。
        write_expect(KBD, 8, 4'b1111, 0);

        read_expect(KBD + 12, 9);

        write_expect(KBD + 8, 1, 4'b1111, 0);
        read_expect(KBD + 8, 0);
        read_expect(KBD + 12, 1);

        $display("CASE: PS/2 frame errors");

        // 错误奇校验不应入队。
        send_ps2_byte(8'h55, 1, 0);

        read_expect(KBD + 4, 8);
        read_expect(KBD + 8, 2);
        read_expect(KBD + 12, 5);

        write_expect(KBD + 8, 2, 4'b1111, 0);
        read_expect(KBD + 8, 0);

        // 停止位为 0，同样拒绝该帧。
        send_ps2_byte(8'h66, 0, 1);

        read_expect(KBD + 4, 8);
        read_expect(KBD + 8, 2);

        write_expect(KBD + 8, 2, 4'b1111, 0);

        // 只发送起始位，然后停止提供采样沿。
        send_ps2_bit(1'b0);
        ps2_data = 1'b1;

        #2_100_000;

        read_expect(KBD + 4, 8);
        read_expect(KBD + 8, 2);

        write_expect(KBD + 8, 2, 4'b1111, 0);

        // 错误后应能重新接收正常帧。
        send_ps2_byte(8'h1C, 0, 0);

        read_expect(KBD + 4, 9);
        read_expect(KBD + 32'h120, 32'h1C);

        $display("CASE: system reset and RAM retention");

        @(negedge clk);
        reset = 1'b1;

        repeat (5)
            @(negedge clk);

        reset = 1'b0;

        read_expect(DISPLAY + 0, 0);
        read_expect(DISPLAY + 4, 0);
        read_expect(DISPLAY + 8, 0);
        read_expect(DISPLAY + 12, 3);

        read_expect(GPIO + 4, 0);

        read_expect(KBD + 0, 0);
        read_expect(KBD + 4, 0);
        read_expect(KBD + 8, 0);
        read_expect(KBD + 12, 1);

        // 复位只清除接口状态，不逐项清空 RAM。
        read_expect(DMEM, 32'h2233_11DD);
        read_expect(32'h0011_FFFC, 32'hDEAD_BEEF);
        read_expect(VRAM, 32'h445A_4241);
        check_character(2, 8'h5A);
        read_expect(32'h0020_2000,32'h0603_0701);

        access_bus(0, TIMER, 0, 0, 0, value);
        check(value < 100, "Timer must restart after reset");

        $display("----------------------------------------");
        $display("Checks: %0d Errors: %0d", checks, errors);

        if (errors == 0)
            $display("RESULT: PASS");
        else
            $display("RESULT: FAIL");

        $finish;
    end

    initial begin
        #30_000_000;
        $fatal(1, "Global simulation timeout");
    end

endmodule
