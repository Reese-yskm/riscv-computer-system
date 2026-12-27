// 硬件模块 | timer_device.v | 提供计时寄存器
`include "soc_defs.vh"

// ============================================================
// 定时器外设
// 连接 soc_interconnect 的 6 号目标。
//
// 功能：
// 提供系统复位后经过的微秒数，使用 64 位无符号计数器。
// 50 MHz 时钟下，每 50 个时钟周期累计 1 微秒。
//
// 地址          寄存器              访问方式
// 0x00500000    微秒计数低 32 位     只读
// 0x00500004    微秒计数高 32 位     只读
//
// 只允许按 4 字节对齐的读取。
// 写入或访问未定义寄存器，返回错误，不影响计数。
//
// 定时器不因 CPU 等待访存而暂停。
// 复位清零计数器，普通软件不能修改当前时间。
//
// 软件读取完整 64 位计数值的方法：
// 1. 读取高 32 位，保存为 high1。
// 2. 读取低 32 位，保存为 low。
// 3. 再读取高 32 位，保存为 high2。
// 4. high1 == high2 时，结果为 {high1, low}。
//    否则说明读取期间低位发生回绕，需要重新读取。
//
// 每次总线读取都保存一个快照。
// 响应等待期间，返回值不会跟随计数器变化。
//
// CLOCK_HZ 必须不小于 1 MHz，且是 1 MHz 的整数倍。
// 基础系统使用 50 MHz，满足此条件。
// ============================================================

module timer_device #(
    parameter integer CLOCK_HZ = `SOC_SYS_CLK_HZ
)(
    input  wire        clk,
    input  wire        reset,

    // ========================================================
    // CPU 访问接口
    // 保留统一写接口，但本外设不允许写入。
    // ========================================================

    input  wire        req_valid,  // CPU 请求有效
    output wire        req_ready,  // 可以接收请求
    input  wire [31:0] req_addr,   // 完整系统字节地址
    input  wire        req_write,  // 写请求返回错误
    input  wire [31:0] req_wdata,  // 只读外设，不使用此输入
    input  wire [3:0]  req_wstrb,  // 只读外设，不使用此输入

    output reg         rsp_valid, // 本次访问响应有效
    input  wire        rsp_ready, // 互连可以接收响应
    output wire [31:0] rsp_rdata, // 读取的时间快照
    output reg         rsp_error  // 地址或访问方式错误
);

    // ========================================================
    // 内部寄存器偏移
    // ========================================================

    localparam [31:0] TIME_LOW_OFFSET  = 32'h0000_0000;
    localparam [31:0] TIME_HIGH_OFFSET = 32'h0000_0004;

    // ========================================================
    // 微秒计数器
    // ========================================================

    localparam integer CYCLES_PER_US = CLOCK_HZ / 1_000_000;

    reg [31:0] cycle_count;        // 当前微秒内经过的时钟周期数
    reg [63:0] time_us;            // 系统复位后经过的微秒数

    always @(posedge clk) begin
        if (reset) begin
            cycle_count <= 32'd0;
            time_us     <= 64'd0;
        end
        else begin
            if (cycle_count == CYCLES_PER_US - 1) begin
                cycle_count <= 32'd0;
                time_us     <= time_us + 64'd1;
            end
            else begin
                cycle_count <= cycle_count + 32'd1;
            end
        end
    end

    // ========================================================
    // 请求握手与地址检查
    // ========================================================

    wire        accept;           // 本周期接收到请求
    wire        address_ok;       // 地址属于定时器且按字对齐
    wire [31:0] reg_offset;       // 相对于定时器基址的偏移
    wire        register_hit;     // 访问的是已实现的寄存器
    wire        request_error;    // 当前请求应返回错误

    assign req_ready = !reset && !rsp_valid;

    assign accept = req_valid && req_ready;

    assign address_ok =
        (req_addr >= `SOC_TIMER_BASE) &&
        (req_addr < (`SOC_TIMER_BASE + `SOC_TIMER_BYTES)) &&
        (req_addr[1:0] == 2'b00);

    assign reg_offset = req_addr - `SOC_TIMER_BASE;

    assign register_hit =
        (reg_offset == TIME_LOW_OFFSET) ||
        (reg_offset == TIME_HIGH_OFFSET);

    assign request_error =
        !address_ok || !register_hit || req_write;

    // ========================================================
    // 读取数据选择
    // ========================================================

    wire [31:0] selected_rdata;

    assign selected_rdata =
        (reg_offset == TIME_HIGH_OFFSET)
        ? time_us[63:32]
        : time_us[31:0];

    // ========================================================
    // 响应控制
    // 接收请求时保存快照，等待期间保持不变。
    // ========================================================

    reg [31:0] read_data;          // 本次访问的时间快照

    always @(posedge clk) begin
        if (reset) begin
            rsp_valid <= 1'b0;
            rsp_error <= 1'b0;
            read_data <= 32'd0;
        end
        else begin
            if (accept) begin
                rsp_valid <= 1'b1;
                rsp_error <= request_error;

                if (!request_error)
                    read_data <= selected_rdata;
                else
                    read_data <= 32'd0;
            end
            else if (rsp_valid && rsp_ready) begin
                rsp_valid <= 1'b0;
                rsp_error <= 1'b0;
            end
        end
    end

    assign rsp_rdata =
        (rsp_valid && !rsp_error)
        ? read_data
        : 32'd0;

endmodule