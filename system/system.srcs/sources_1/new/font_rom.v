// 硬件模块 | font_rom.v | 读取字符点阵
`include "soc_defs.vh"

// ============================================================
// 字模 ROM
//
// 功能：
// 根据 ASCII 码和字符内部行号，读取一整行字符点阵。
// 本模块由字符渲染模块使用，不直接连接 CPU 访存互连。
//
// 容量及格式：
// 256 个字符，每个字符 16 行，共 4096 个存储单元。
// 每个存储单元为 12 位，其中低 9 位对应字符格的 9 列。
// bit0 是最左侧像素，bit8 是最右侧像素。
// bit 为 1 表示字形像素，bit 为 0 表示背景像素。
//
// 地址规则：
// font_addr = {ASCII[7:0], glyph_row[3:0]}
// 等价于 ASCII * 16 + glyph_row。
//
// 读取时序：
// 上升沿采样 font_addr，上升沿后输出对应 font_data。
// 为一级同步读取，不额外增加输出流水级。
//
// 初始化文件：
// ascii_font.mem，每项为一个 12 位十六进制数。
// 初始化文件必须加入工程并随仓库提交。
// 使用文件名引用，不依赖某位成员电脑上的绝对路径。
//
// ROM 内容在 FPGA 配置时初始化。
// 按钮复位不修改 ROM，也不需要重新加载字模。
// ============================================================

module font_rom #(
    parameter INIT_FILE = "ascii_font.mem"
)(
    input  wire clk, // 基础系统的 50 MHz 时钟

    input  wire [`SOC_FONT_ADDR_WIDTH-1:0] font_addr,
    output reg  [`SOC_FONT_DATA_WIDTH-1:0] font_data
);

    (* rom_style = "block" *)
    reg [`SOC_FONT_DATA_WIDTH-1:0]
        rom [0:`SOC_FONT_WORDS-1];

    integer i;

    initial begin
        // 先清零，再读取字模文件。
        // 字模文件应完整提供 4096 项。
        for (i = 0; i < `SOC_FONT_WORDS; i = i + 1)
            rom[i] = 12'd0;

        $readmemh(INIT_FILE, rom);
    end

    // 同步读取一整行点阵。
    // 输出不加复位，保持 ROM 同步读端口的实现形式。
    always @(posedge clk) begin
        font_data <= rom[font_addr];
    end

endmodule