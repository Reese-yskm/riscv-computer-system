// 硬件模块 | vga_ctrl.v | 产生 VGA 扫描时序
// ============================================================
// VGA 时序控制模块
//
// 显示模式：
// 可见画面 640 × 480，使用 50 MHz 系统时钟、25 MHz 像素推进率。
// 每行共 800 个像素时钟，每帧共 525 行。
// 对应帧率约为 59.52 Hz。
//
// 水平时序：
// 计数范围     长度      含义
// 0～95        96        行同步，低电平有效
// 96～143      48        行后沿
// 144～783     640       可见区域
// 784～799     16        行前沿
//
// 垂直时序：
// 计数范围     长度      含义
// 0～1         2         场同步，低电平有效
// 2～34        33        场后沿
// 35～514      480       可见区域
// 515～524     10        场前沿
//
// 坐标接口：
// h_addr、v_addr 是尚未延迟的可见区域坐标。
// 可见区域内：h_addr 为 0～639，v_addr 为 0～479。
// 消隐区域内：两者均输出 1023，使 renderer 判断为非字符区域。
//
// 颜色接口：
// pixel_data 来自 text_renderer。
// renderer 中显存、字模各延迟一级，颜色共延迟两级。
// 本模块将行同步、场同步及显示有效标志同样延迟两级。
// RGB 输出采用组合连接，不额外增加寄存器延迟。
//
// 物理输出：
// RGB444，每种颜色 4 位。
// hsync、vsync 均为低电平有效。
// 消隐期间 RGB 强制输出黑色。
//
// ============================================================

`include "soc_defs.vh"

module vga_ctrl #(
    parameter integer CLOCK_HZ = `SOC_SYS_CLK_HZ,
    parameter integer PIXEL_HZ = `SOC_PIXEL_CLK_HZ
)(
    input  wire        clk,        // 50 MHz 系统时钟
    input  wire        reset,      // 高电平同步复位

    input  wire [11:0] pixel_data, // renderer 输出的两级延迟颜色

    output wire [9:0]  h_addr,     // 当前输入像素的横坐标
    output wire [9:0]  v_addr,     // 当前输入像素的纵坐标

    output wire [3:0]  vga_r,      // 红色分量
    output wire [3:0]  vga_g,      // 绿色分量
    output wire [3:0]  vga_b,      // 蓝色分量

    output wire        hsync,      // 延迟两级后的行同步信号
    output wire        vsync,      // 延迟两级后的场同步信号
    output wire        video_active // 延迟两级后的显示有效标志
);

    // ========================================================
    // 水平时序参数，单位为像素时钟
    // ========================================================

    localparam [9:0] H_SYNC   = 10'd96;
    localparam [9:0] H_BACK   = 10'd48;
    localparam [9:0] H_ACTIVE = 10'd640;
    localparam [9:0] H_FRONT  = 10'd16;

    localparam [9:0] H_START = H_SYNC + H_BACK;
    localparam [9:0] H_END   = H_START + H_ACTIVE;
    localparam [9:0] H_TOTAL = H_END + H_FRONT;

    // ========================================================
    // 垂直时序参数，单位为行
    // ========================================================

    localparam [9:0] V_SYNC   = 10'd2;
    localparam [9:0] V_BACK   = 10'd33;
    localparam [9:0] V_ACTIVE = 10'd480;
    localparam [9:0] V_FRONT  = 10'd10;

    localparam [9:0] V_START = V_SYNC + V_BACK;
    localparam [9:0] V_END   = V_START + V_ACTIVE;
    localparam [9:0] V_TOTAL = V_END + V_FRONT;

    // ========================================================
    // 扫描计数器
    // ========================================================

    // CLOCK_HZ 必须为 PIXEL_HZ 的正整数倍；当前为 2。
    // 这里只控制计数使能，存储器与像素/同步流水仍每拍更新。
    localparam integer CYCLES_PER_PIXEL = CLOCK_HZ / PIXEL_HZ;
    reg [31:0] pixel_phase;
    wire pixel_advance = pixel_phase == CYCLES_PER_PIXEL - 1;

    reg [9:0] h_count;            // 当前行内的像素时钟计数
    reg [9:0] v_count;            // 当前帧内的行计数

    always @(posedge clk) begin
        if (reset) begin
            h_count <= 10'd0;
            v_count <= 10'd0;
            pixel_phase <= 0;
        end
        else if (pixel_advance) begin
            pixel_phase <= 0;
            if (h_count == H_TOTAL - 10'd1) begin
                h_count <= 10'd0;

                if (v_count == V_TOTAL - 10'd1)
                    v_count <= 10'd0;
                else
                    v_count <= v_count + 10'd1;
            end
            else begin
                h_count <= h_count + 10'd1;
            end
        end else begin
            pixel_phase <= pixel_phase + 1;
        end
    end

    // ========================================================
    // 未延迟的同步信号和显示有效标志
    // ========================================================

    wire hsync_raw;              // 当前扫描位置的行同步信号
    wire vsync_raw;              // 当前扫描位置的场同步信号
    wire active_raw;             // 当前扫描位置属于可见区域

    assign hsync_raw = (h_count >= H_SYNC);
    assign vsync_raw = (v_count >= V_SYNC);

    assign active_raw =
        (h_count >= H_START) &&
        (h_count <  H_END) &&
        (v_count >= V_START) &&
        (v_count <  V_END);

    // ========================================================
    // 输入 renderer 的坐标
    // 消隐时输出无效坐标，避免重复生成可见字符。
    // ========================================================

    assign h_addr =
        active_raw
        ? (h_count - H_START)
        : 10'd1023;

    assign v_addr =
        active_raw
        ? (v_count - V_START)
        : 10'd1023;

    // ========================================================
    // 与 renderer 的两级读取延迟对齐
    // ========================================================

    reg hsync_d1;                // 行同步延迟一级
    reg hsync_d2;                // 行同步延迟两级
    reg vsync_d1;                // 场同步延迟一级
    reg vsync_d2;                // 场同步延迟两级

    reg active_d1;               // 显示有效标志延迟一级
    reg active_d2;               // 显示有效标志延迟两级

    always @(posedge clk) begin
        if (reset) begin
            hsync_d1 <= 1'b1;
            hsync_d2 <= 1'b1;
            vsync_d1 <= 1'b1;
            vsync_d2 <= 1'b1;

            active_d1 <= 1'b0;
            active_d2 <= 1'b0;
        end
        else begin
            hsync_d1 <= hsync_raw;
            hsync_d2 <= hsync_d1;

            vsync_d1 <= vsync_raw;
            vsync_d2 <= vsync_d1;

            active_d1 <= active_raw;
            active_d2 <= active_d1;
        end
    end

    // ========================================================
    // VGA 输出
    // 不再增加输出寄存器，保持颜色与同步信号的对齐关系。
    // ========================================================

    assign hsync = reset ? 1'b1 : hsync_d2;
    assign vsync = reset ? 1'b1 : vsync_d2;

    assign video_active = !reset && active_d2;

    assign vga_r =
        video_active ? pixel_data[11:8] : 4'd0;

    assign vga_g =
        video_active ? pixel_data[7:4] : 4'd0;

    assign vga_b =
        video_active ? pixel_data[3:0] : 4'd0;

endmodule