// 硬件模块 | gpio_device.v | 映射板级输入输出
`include "soc_defs.vh"

// ============================================================
// GPIO 外设
// 连接 soc_interconnect 的 5 号目标。
//
// 功能：
// 1. 读取板载 16 个拨码开关。
// 2. 控制板载 16 个 LED。
// 3. 触发固定提示音，硬件计时，不阻塞 CPU。
//
// 地址          寄存器          访问方式与含义
// 0x00400000    开关状态        只读，低 16 位对应 SW[15:0]
// 0x00400004    LED 状态        可读写，低 16 位对应 LED[15:0]
// 0x00400008    提示音控制      写 bit0=1 触发；读 bit0 为忙状态
//
// 读取时高 16 位返回 0。
// 写 LED 时只保存低 16 位，高 16 位忽略。
// LED 输出高电平表示点亮，复位后全部熄灭。
//
// 所有访问必须按 4 字节对齐。
// 写 LED、提示音控制必须使用完整的 32 位写入。
// 写开关寄存器或访问未定义地址，返回错误。
//
// 开关输入经过两级寄存器同步。
// 同步用于降低异步输入带来的亚稳态传播风险，
// 不等于机械消抖；软件读取的是同步后的开关电平。
// 本模块不检测开关边沿，也不产生中断。
// ============================================================

module gpio_device (
    input  wire        clk,
    input  wire        reset,

    input wire [31:0] accel_xy, accel_sequence,
    input  wire [15:0] switches,   // 板载拨码开关输入
    output reg  [15:0] leds,      // 板载 LED 输出

    input  wire        beep_busy, // 提示音正在播放
    output reg [2:0]   beep_sound,
    output reg         beep_start,// 单周期触发脉冲

    // ========================================================
    // CPU 访问接口
    // ========================================================

    input  wire        req_valid,  // CPU 请求有效
    output wire        req_ready,  // 可以接收请求
    input  wire [31:0] req_addr,   // 完整系统字节地址
    input  wire        req_write,  // 1：写；0：读
    input  wire [31:0] req_wdata,  // 寄存器写入值
    input  wire [3:0]  req_wstrb,  // 写寄存器必须为 4'b1111

    output reg         rsp_valid, // 本次访问响应有效
    input  wire        rsp_ready, // 互连可以接收响应
    output wire [31:0] rsp_rdata, // 读取的寄存器快照
    output reg         rsp_error  // 地址或访问方式错误
);

    // ========================================================
    // 内部寄存器偏移
    // ========================================================

    localparam [31:0] SWITCH_OFFSET = 32'h0000_0000;
    localparam [31:0] LED_OFFSET    = 32'h0000_0004;
    localparam [31:0] BEEP_OFFSET   = 32'h0000_0008;

    // ========================================================
    // 开关输入同步
    // 各位独立同步，不保证多个开关同时变化时被原子采样。
    // 软件应在开关稳定后读取。
    // ========================================================

    (* ASYNC_REG = "TRUE" *)
    reg [15:0] switches_meta;     // 第一级同步寄存器

    (* ASYNC_REG = "TRUE" *)
    reg [15:0] switches_sync;     // 第二级同步寄存器

    always @(posedge clk) begin
        if (reset) begin
            switches_meta <= 16'd0;
            switches_sync <= 16'd0;
        end
        else begin
            switches_meta <= switches;
            switches_sync <= switches_meta;
        end
    end

    // ========================================================
    // 请求握手与地址检查
    // ========================================================

    wire        accept;           // 本周期接收到 CPU 请求
    wire        address_ok;       // 地址属于 GPIO 且按字对齐
    wire [31:0] reg_offset;       // 相对于 GPIO 基址的偏移
    wire        switch_hit;       // 访问开关寄存器
    wire        led_hit;          // 访问 LED 寄存器
    wire        register_hit;     // 访问已实现的寄存器
    wire        request_error;    // 当前请求应返回错误

    assign req_ready = !reset && !rsp_valid;

    assign accept = req_valid && req_ready;

    assign address_ok =
        (req_addr >= `SOC_GPIO_BASE) &&
        (req_addr < (`SOC_GPIO_BASE + `SOC_GPIO_BYTES)) &&
        (req_addr[1:0] == 2'b00);

    assign reg_offset = req_addr - `SOC_GPIO_BASE;

    assign switch_hit = (reg_offset == SWITCH_OFFSET);
    assign led_hit    = (reg_offset == LED_OFFSET);

    wire beep_hit = (reg_offset == BEEP_OFFSET);
    wire accel_seq_hit = reg_offset == 32'h0c;
    wire accel_xy_hit = reg_offset == 32'h10;
    assign register_hit = switch_hit || led_hit || beep_hit || accel_seq_hit || accel_xy_hit;

    assign request_error =
        !address_ok ||
        !register_hit ||
        (req_write && (!(led_hit || beep_hit) || (req_wstrb != 4'b1111)));

    // ========================================================
    // LED 输出寄存器和提示音单周期触发
    // 只在对应合法写请求被接收时更新一次。
    // ========================================================

    always @(posedge clk) begin
        if (reset) begin
            leds <= 16'd0;
            beep_start <= 1'b0;
            beep_sound <= 3'd0;
        end
        else begin
            beep_start <= accept && req_write && !request_error && beep_hit && req_wdata[0];
            if (accept && req_write && !request_error && beep_hit && req_wdata[0])
                beep_sound <= req_wdata[3:1];
            if (accept && req_write && !request_error && led_hit)
                leds <= req_wdata[15:0];
        end
    end

    // ========================================================
    // 寄存器读取选择
    // LED 读取返回其输出寄存器当前保存的值。
    // ========================================================

    wire [31:0] selected_rdata;

    assign selected_rdata =
        accel_seq_hit ? accel_sequence :
        accel_xy_hit ? accel_xy :
        beep_hit ? {30'd0, 1'b1, beep_busy} :
        led_hit
        ? {16'd0, leds}
        : {16'd0, switches_sync};

    // ========================================================
    // 响应控制
    // 读取时保存快照，防止开关变化影响等待中的响应。
    // ========================================================

    reg [31:0] read_data;          // 本次读取的寄存器快照
    reg        response_is_read;  // 当前响应是否对应读操作

    always @(posedge clk) begin
        if (reset) begin
            rsp_valid        <= 1'b0;
            rsp_error        <= 1'b0;
            read_data        <= 32'd0;
            response_is_read <= 1'b0;
        end
        else begin
            if (accept) begin
                rsp_valid        <= 1'b1;
                rsp_error        <= request_error;
                response_is_read <= !req_write;

                if (!req_write && !request_error)
                    read_data <= selected_rdata;
                else
                    read_data <= 32'd0;
            end
            else if (rsp_valid && rsp_ready) begin
                rsp_valid        <= 1'b0;
                rsp_error        <= 1'b0;
                response_is_read <= 1'b0;
            end
        end
    end

    assign rsp_rdata =
        (rsp_valid && !rsp_error && response_is_read)
        ? read_data
        : 32'd0;

endmodule