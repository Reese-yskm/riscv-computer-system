// 硬件模块 | text_renderer.v | 合成字符与光标像素
`include "soc_defs.vh"

// ============================================================
// 字符渲染模块
//
// 功能：
// 根据 VGA 当前像素坐标，读取字符显存及字模，输出像素颜色。
// 同时在软件指定的位置叠加竖线光标。
//
// 显示参数：
// VGA 可见画面：640 × 480。
// 字符区域：70 列 × 30 行。
// 每个字符格：9 × 16 像素。
// 字符区域宽 630 像素，右侧剩余 10 像素显示黑色背景。
//
// 显存组织：
// 缓存 64 个物理行，每行占 128 字节。
// 每个字节保存一个 ASCII 码。
// 物理行 = (top_row + 屏幕行) % 64。
// char_addr = 物理行 * 128 + 字符列。
//
// 输入显示状态：
// top_row：屏幕首行对应的显存物理行，范围 0～63。
// cursor_row：光标屏幕行，范围 0～29。
// cursor_col：光标列，范围 0～70。
// cursor_enable：是否显示光标。
// cursor_blink：是否允许光标闪烁。
//
// 光标规则：
// 列 0～69：在对应字符格最左侧绘制一像素宽的竖线。
// 列 70：在最后一个字符格最右侧绘制竖线。
// 竖线覆盖字符格的 16 行。
// 开启闪烁时，每半秒翻转一次亮灭状态。
// 关闭闪烁但开启光标时，光标常亮。
//
// 时序约定：
// text_vram 的显示读取延迟为一级。
// font_rom 的读取延迟为一级。
// 从输入像素坐标到输出颜色，共经过两级同步读取。
// 格内行号延迟一级，用于与 ASCII 码组合字模地址。
// 格内列号、文本区域标志和光标像素标志延迟两级。
//
// 本模块只输出颜色，不产生行场同步信号。
// 后续 VGA 控制器需要将同步信号、显示有效信号延迟两级，
// 使它们与本模块输出的颜色对应同一个像素。
//
// 本模块不处理文本编辑，不搬移或清空显存。
// ============================================================

module text_renderer #(
    parameter integer CLOCK_HZ = `SOC_SYS_CLK_HZ
)(
    input  wire        clk,
    input  wire        reset,

    // ========================================================
    // 当前像素坐标
    // 由 VGA 时序模块提供尚未延迟的可见区域坐标。
    // ========================================================

    input  wire [9:0]  h_addr,     // 当前像素横坐标
    input  wire [9:0]  v_addr,     // 当前像素纵坐标

    // ========================================================
    // 软件控制的显示状态
    // 来自 display_regs。
    // ========================================================

    input  wire [5:0]  top_row,
    input  wire [4:0]  cursor_row,
    input  wire [6:0]  cursor_col,
    input  wire        cursor_enable,
    input  wire        cursor_blink,

    // ========================================================
    // 字符显存接口
    // 连接 text_vram 的同步显示读端口。
    // ========================================================

    output wire [12:0] char_addr,  // 显存内部的字节地址
    input  wire [7:0]  char_attr,  // 同字符的 {背景,前景} 调色板索引
    input  wire [7:0]  char_data,  // 上一级读取的 ASCII 码

    // ========================================================
    // 字模 ROM 接口
    // ========================================================

    output wire [11:0] font_addr,  // {ASCII, 格内行号}
    input  wire [11:0] font_data,  // 一整行点阵，低 9 位有效

    // ========================================================
    // 像素颜色
    // RGB444：属性控制前景和背景，竖线光标固定白色。
    // ========================================================

    output wire [11:0] vga_data
);

    // ========================================================
    // 像素坐标转换
    // ========================================================

    wire       in_text_area;      // 当前像素位于字符区域
    wire [6:0] char_col;          // 当前字符格的列号
    wire [4:0] char_row;          // 当前字符格的屏幕行号
    wire [3:0] glyph_col;         // 字符格内部列号，0～8
    wire [3:0] glyph_row;         // 字符格内部行号，0～15

    assign in_text_area =
        (h_addr < 10'd630) &&
        (v_addr < 10'd480);

    assign char_col  = h_addr / 10'd9;
    assign glyph_col = h_addr % 10'd9;

    assign char_row  = v_addr[8:4];
    assign glyph_row = v_addr[3:0];

    // ========================================================
    // 循环显存的物理行映射
    // 64 是 2 的幂，取低 6 位即完成模 64。
    // ========================================================

    wire [6:0] row_sum;           // 起始行与屏幕行相加的结果
    wire [5:0] physical_row;      // 映射后的显存物理行

    assign row_sum =
        {1'b0, top_row} + {2'b00, char_row};

    assign physical_row = row_sum[5:0];

    // 每行跨度为 128 字节。
    // 拼接等价于 physical_row * 128 + char_col。
    assign char_addr =
        in_text_area
        ? {physical_row, char_col}
        : 13'd0;

    // ========================================================
    // 光标闪烁计数
    // 50 MHz 下计满 25000000 拍，翻转一次亮灭状态。
    // 完整的亮灭周期为 1 秒。
    // ========================================================

    localparam integer BLINK_HALF_CYCLES = CLOCK_HZ / 2;

    reg [31:0] blink_count;       // 当前半秒内经过的周期数
    reg        blink_on;          // 闪烁计数产生的光标亮灭状态

    always @(posedge clk) begin
        if (reset) begin
            blink_count <= 32'd0;
            blink_on    <= 1'b1;
        end
        else begin
            if (blink_count == BLINK_HALF_CYCLES - 1) begin
                blink_count <= 32'd0;
                blink_on    <= !blink_on;
            end
            else begin
                blink_count <= blink_count + 32'd1;
            end
        end
    end

    // ========================================================
    // 当前输入坐标是否属于光标竖线
    // 先在当前坐标下判断，再与对应像素一起延迟两级。
    // ========================================================

    wire cursor_visible;         // 当前允许光标点亮
    wire cursor_pixel;           // 当前输入像素应显示光标

    assign cursor_visible =
        cursor_enable && (!cursor_blink || blink_on);

    assign cursor_pixel =
        in_text_area &&
        cursor_visible &&
        (char_row == cursor_row) &&
        (
            // 普通光标：当前字符格最左一列。
            ((cursor_col < 7'd70) &&
             (char_col == cursor_col) &&
             (glyph_col == 4'd0))

            ||

            // 满行末尾光标：最后一个字符格最右一列。
            ((cursor_col == 7'd70) &&
             (char_col == 7'd69) &&
             (glyph_col == 4'd8))
        );

    // ========================================================
    // 与两级同步读取对应的像素信息流水线
    // ========================================================

    reg [7:0] char_attr_d2;       // 再延迟一拍，与字模输出对齐
    reg [3:0] glyph_row_d1;       // 等待 ASCII 读出后的格内行号
    reg [3:0] glyph_col_d1;       // 等待显存读取后的格内列号
    reg [3:0] glyph_col_d2;       // 等待字模读取后的格内列号

    reg       in_text_area_d1;   // 字符区域标志延迟一级
    reg       in_text_area_d2;   // 字符区域标志延迟两级

    reg       cursor_pixel_d1;   // 光标像素标志延迟一级
    reg       cursor_pixel_d2;   // 光标像素标志延迟两级

    always @(posedge clk) begin
        if (reset) begin
            char_attr_d2    <= 8'h07;
            glyph_row_d1    <= 4'd0;
            glyph_col_d1    <= 4'd0;
            glyph_col_d2    <= 4'd0;

            in_text_area_d1 <= 1'b0;
            in_text_area_d2 <= 1'b0;

            cursor_pixel_d1 <= 1'b0;
            cursor_pixel_d2 <= 1'b0;
        end
        else begin
            // 显存读出 ASCII 时，同步保存该像素的信息。
            glyph_row_d1    <= glyph_row;
            glyph_col_d1    <= glyph_col;
            in_text_area_d1 <= in_text_area;
            cursor_pixel_d1 <= cursor_pixel;

            // 字模读出整行时，列号和像素标志再延迟一级。
            char_attr_d2    <= char_attr;
            glyph_col_d2    <= glyph_col_d1;
            in_text_area_d2 <= in_text_area_d1;
            cursor_pixel_d2 <= cursor_pixel_d1;
        end
    end

    // ========================================================
    // 字模地址
    // ASCII 与延迟一级的格内行号属于同一个输入像素。
    // ========================================================

    assign font_addr = {char_data, glyph_row_d1};

    // ========================================================
    // 最终像素颜色
    // 字模 bit0 对应最左侧像素。
    // 字形或光标任意一个需要点亮，即输出白色。
    // ========================================================

    wire glyph_pixel;            // 当前输出像素属于字符字形

    assign glyph_pixel = font_data[glyph_col_d2];

    // 固定 16 色调色板：黑、红、绿、黄、蓝、品红、青、白及亮色。
    // 编号 7 保留纯白，兼容原黑白显示；属性随字符而非全屏变化。
    function [11:0] palette;
        input [3:0] index;
        begin
            case (index)
                4'h0: palette=12'h000; 4'h1: palette=12'hC00;
                4'h2: palette=12'h0C0; 4'h3: palette=12'hCC0;
                4'h4: palette=12'h00C; 4'h5: palette=12'hC0C;
                4'h6: palette=12'h0CC; 4'h7: palette=12'hFFF;
                4'h8: palette=12'h666; 4'h9: palette=12'hF66;
                4'hA: palette=12'h6F6; 4'hB: palette=12'hFF6;
                4'hC: palette=12'h66F; 4'hD: palette=12'hF6F;
                4'hE: palette=12'h6FF; 4'hF: palette=12'hFFF;
                default: palette=12'h000;
            endcase
        end
    endfunction

    assign vga_data = (reset || !in_text_area_d2) ? 12'h000 :
        cursor_pixel_d2 ? 12'hFFF :
        glyph_pixel ? palette(char_attr_d2[3:0]) : palette(char_attr_d2[7:4]);

endmodule
