// 硬件模块 | text_vram.v | 保存字符及颜色属性
`include "soc_defs.vh"

module text_vram (
    input  wire        clk,
    input  wire        reset,

    // ========================================================
    // CPU 访问端口
    // 连接 soc_interconnect 的 2 号目标。
    // ========================================================

    input  wire        req_valid,  // CPU 访问请求有效
    output wire        req_ready,  // 可以接收访问请求
    input  wire [31:0] req_addr,   // 完整系统字节地址
    input  wire        req_write,  // 1：写；0：读
    input  wire [31:0] req_wdata,  // 按字节通道排列的写数据
    input  wire [3:0]  req_wstrb,  // 每一位控制一个字节的写入

    output reg         rsp_valid, // CPU 访问响应有效
    input  wire        rsp_ready, // 互连可以接收响应
    output wire [31:0] rsp_rdata, // CPU 读取的完整 32 位数据
    output reg         rsp_error, // 地址或访问错误

    // ========================================================
    // 显示读端口
    // 地址是显存内部的字节索引，不是完整系统地址。
    // 输入地址在上升沿采样，上升沿后输出对应 ASCII 码。
    // ========================================================

    input  wire [12:0] char_addr,  // 显存内字符地址：0～8191
    output wire [7:0]  char_data,  // 同步读取的 ASCII 码
    output wire [7:0]  char_attr   // 同拍属性，{背景色,前景色}
);

    // ========================================================
    // 显存阵列
    // 2048 个 32 位单元，共 8192 字节。
    // 每个单元保存四个连续字符。
    // ========================================================

    localparam integer WORD_COUNT = `SOC_TEXT_PLANE_BYTES / 4;

    (* ram_style = "block" *)
    reg [31:0] ram [0:WORD_COUNT-1];

    // 属性位于 0x00202000～0x00203FFF，索引与字符一一对应。
    // 写字符恢复对应属性为 0x07，兼容旧黑白软件。
    // 彩色软件先写字符再写属性；滚屏必须同时搬运两者。
    (* ram_style = "block" *)
    reg [31:0] attr_ram [0:WORD_COUNT-1];

    integer i;

    initial begin
        // FPGA 配置后、仿真开始时，所有字符初始化为空格。
        // 按钮复位不重新执行这里的初始化。
        for (i = 0; i < WORD_COUNT; i = i + 1) begin
            ram[i] = 32'h2020_2020;
            attr_ram[i] = 32'h0707_0707;
        end
    end

    // ========================================================
    // CPU 地址检查与内部索引
    // ========================================================

    wire        address_ok;       // CPU 地址合法且按字对齐
    wire [31:0] byte_offset;      // CPU 地址相对显存的字节偏移
    wire attr_selected = byte_offset[13]; // 0：字符，1：属性
    wire [10:0] cpu_word_index;   // CPU 访问的 32 位字索引

    assign address_ok =
        (req_addr >= `SOC_VRAM_BASE) &&
        (req_addr < (`SOC_VRAM_BASE + `SOC_VRAM_BYTES)) &&
        (req_addr[1:0] == 2'b00);

    assign byte_offset = req_addr - `SOC_VRAM_BASE;

    // 8 KiB 需要 13 位字节偏移。
    // 去掉最低两位，得到 11 位的 32 位字索引。
    assign cpu_word_index = byte_offset[12:2];

    // ========================================================
    // CPU 请求握手
    // 每次只处理一笔事务。
    // ========================================================

    wire accept;                  // 本周期接收到 CPU 请求
    wire access_ram;              // 本周期实际访问显存

    assign req_ready = !reset && !rsp_valid;

    assign accept = req_valid && req_ready;

    assign access_ram = accept && address_ok;

    // ========================================================
    // CPU 同步读写端口
    // 每个字节通道对应一个字符。
    // ========================================================

    reg [31:0] cpu_attr_read_data; // 属性平面独立同步读口
    reg response_attr;
    reg [31:0] cpu_read_data;      // CPU 端口同步读取的数据

    genvar lane;
    generate
        for (lane=0; lane<4; lane=lane+1) begin : byte_lanes
            always @(posedge clk) begin
                if (access_ram && req_write && req_wstrb[lane]) begin
                    if (attr_selected)
                        attr_ram[cpu_word_index][lane*8 +: 8] <= req_wdata[lane*8 +: 8];
                    else begin
                        ram[cpu_word_index][lane*8 +: 8] <= req_wdata[lane*8 +: 8];
                        attr_ram[cpu_word_index][lane*8 +: 8] <= 8'h07;
                    end
                end
            end
        end
    endgenerate

    always @(posedge clk) begin
        if (access_ram && !req_write) begin
            cpu_read_data <= ram[cpu_word_index];
            cpu_attr_read_data <= attr_ram[cpu_word_index];
        end
    end

    // ========================================================
    // 显示同步读端口
    // 先读取包含目标字符的 32 位字，再选择其中一个字节。
    // 字节选择号与读数据一起延迟一拍，保证对应同一个地址。
    // ========================================================

    wire [10:0] display_word_index; // 显示端读取的 32 位字索引

    reg  [31:0] display_attr_data; // 同一索引的属性
    reg  [31:0] display_word_data;  // 显示端同步读取的四个字符
    reg  [1:0]  display_byte_sel;   // 与读出数据对应的字节选择号

    assign display_word_index = char_addr[12:2];

    always @(posedge clk) begin
        display_word_data <= ram[display_word_index];
        display_attr_data <= attr_ram[display_word_index];
        display_byte_sel  <= char_addr[1:0];
    end

    // 小端排列，最低地址对应最低 8 位。
    assign char_data =
        display_word_data[display_byte_sel * 8 +: 8];

    // 颜色与 ASCII 必须使用同一个寄存后的字节选择，延迟相同。
    // 不得漏接此输出，否则渲染器的调色板索引无效，字符变黑。
    assign char_attr =
        display_attr_data[display_byte_sel * 8 +: 8];

    // ========================================================
    // CPU 响应控制
    // 未接收响应时，保持响应状态及读出的数据。
    // ========================================================

    reg response_is_read;         // 当前响应是否对应读操作

    always @(posedge clk) begin
        if (reset) begin
            rsp_valid        <= 1'b0;
            rsp_error        <= 1'b0;
            response_attr    <= 1'b0;
            response_is_read <= 1'b0;
        end
        else begin
            if (accept) begin
                rsp_valid        <= 1'b1;
                rsp_error        <= !address_ok;
                response_is_read <= !req_write;
                response_attr <= attr_selected;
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
        ? (response_attr ? cpu_attr_read_data : cpu_read_data)
        : 32'd0;

endmodule