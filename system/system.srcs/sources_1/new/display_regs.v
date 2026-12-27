// 硬件模块 | display_regs.v | 保存显示控制状态
// ============================================================
// 显示控制寄存器模块
// 连接 soc_interconnect 的 3 号目标。
//
// 地址          寄存器          有效范围或含义
// 0x00210000    起始物理行      0～63
// 0x00210004    光标屏幕行      0～29
// 0x00210008    光标列          0～70
// 0x0021000C    光标控制        bit0：显示；bit1：允许闪烁
//
// 光标列为 70 时，在最后一个字符格的最右侧显示竖线。
// 控制值 0：隐藏；1：常亮；3：闪烁。
//
// 只支持对齐的 32 位读写，写使能必须为 4'b1111。
// 非法访问返回错误，不修改寄存器。
// 本模块只保存显示状态，不搬移或清空显存。
// ============================================================

`include "soc_defs.vh"

module display_regs (
    input  wire        clk,
    input  wire        reset,

    // ========================================================
    // CPU 访问端口
    // 连接 soc_interconnect 的 3 号目标。
    // ========================================================

    input  wire        req_valid,  // 访问请求有效
    output wire        req_ready,  // 可以接收访问请求
    input  wire [31:0] req_addr,   // 完整系统字节地址
    input  wire        req_write,  // 1：写；0：读
    input  wire [31:0] req_wdata,  // 寄存器写入数据
    input  wire [3:0]  req_wstrb,  // 寄存器写入必须为 4'b1111

    output reg         rsp_valid, // 本次访问响应有效
    input  wire        rsp_ready, // 互连可以接收响应
    output wire [31:0] rsp_rdata, // 读取的寄存器值
    output reg         rsp_error, // 地址、数值或访问方式错误

    // ========================================================
    // 显示状态输出
    // 连接后续的字符渲染模块。
    // ========================================================

    output reg  [5:0]  top_row,       // 屏幕首行对应的显存物理行
    output reg  [4:0]  cursor_row,    // 光标所在的屏幕行
    output reg  [6:0]  cursor_col,    // 光标列，70 表示满行末尾
    output wire        cursor_enable, // 是否显示光标
    output wire        cursor_blink   // 是否允许光标闪烁
);

    // ========================================================
    // 光标控制寄存器
    // bit0：显示光标；bit1：允许闪烁。
    // 写入时忽略其余位，读取时其余位返回 0。
    // ========================================================

    reg [1:0] cursor_ctrl;

    assign cursor_enable =
        cursor_ctrl[`DISP_CURSOR_ENABLE_BIT];

    assign cursor_blink =
        cursor_ctrl[`DISP_CURSOR_BLINK_BIT];

    // ========================================================
    // 请求握手与地址检查
    // ========================================================

    wire        accept;           // 本周期接收到请求
    wire        address_ok;       // 地址属于本外设且按字对齐
    wire [31:0] reg_offset;       // 相对于外设基址的字节偏移

    assign req_ready = !reset && !rsp_valid;

    assign accept = req_valid && req_ready;

    assign address_ok =
        (req_addr >= `SOC_DISPLAY_BASE) &&
        (req_addr < (`SOC_DISPLAY_BASE + `SOC_DISPLAY_BYTES)) &&
        (req_addr[1:0] == 2'b00);

    assign reg_offset = req_addr - `SOC_DISPLAY_BASE;

    // ========================================================
    // 寄存器选择、读数据及写入值检查
    // ========================================================

    reg [31:0] selected_rdata;     // 当前地址对应的寄存器内容
    reg        register_hit;      // 地址对应一个已实现的寄存器
    reg        write_value_ok;    // 写入值在允许范围内

    wire       request_error;     // 当前请求是否应返回错误

    always @(*) begin
        selected_rdata = 32'd0;
        register_hit   = 1'b1;
        write_value_ok = 1'b1;

        case (reg_offset)
            `DISP_TOP_ROW_OFFSET: begin
                selected_rdata = {26'd0, top_row};

                // 起始物理行只能是 0～63。
                write_value_ok =
                    (req_wdata < `SOC_TEXT_BUF_ROWS);
            end

            `DISP_CURSOR_ROW_OFFSET: begin
                selected_rdata = {27'd0, cursor_row};

                // 屏幕共有 30 行，编号为 0～29。
                write_value_ok =
                    (req_wdata < `SOC_TEXT_ROWS);
            end

            `DISP_CURSOR_COL_OFFSET: begin
                selected_rdata = {25'd0, cursor_col};

                // 0～69 是字符格位置，70 表示满行末尾。
                write_value_ok =
                    (req_wdata <= `SOC_TEXT_COLS);
            end

            `DISP_CURSOR_CTRL_OFFSET: begin
                selected_rdata = {30'd0, cursor_ctrl};

                // 只使用写入数据的低两位，其余位忽略。
                write_value_ok = 1'b1;
            end

            default: begin
                register_hit   = 1'b0;
                write_value_ok = 1'b0;
            end
        endcase
    end

    assign request_error =
        !address_ok ||
        !register_hit ||
        (req_write &&
         ((req_wstrb != 4'b1111) || !write_value_ok));

    // ========================================================
    // 寄存器写入
    // 只在合法请求被接收时更新一次。
    // 错误请求不会改变显示状态。
    // ========================================================

    always @(posedge clk) begin
        if (reset) begin
            top_row     <= 6'd0;
            cursor_row  <= 5'd0;
            cursor_col  <= 7'd0;
            cursor_ctrl <= 2'b11; // 默认显示闪烁光标
        end
        else if (accept && req_write && !request_error) begin
            case (reg_offset)
                `DISP_TOP_ROW_OFFSET:
                    top_row <= req_wdata[5:0];

                `DISP_CURSOR_ROW_OFFSET:
                    cursor_row <= req_wdata[4:0];

                `DISP_CURSOR_COL_OFFSET:
                    cursor_col <= req_wdata[6:0];

                `DISP_CURSOR_CTRL_OFFSET:
                    cursor_ctrl <= req_wdata[1:0];

                default: begin
                    // 未定义寄存器已经由 request_error 拦截。
                end
            endcase
        end
    end

    // ========================================================
    // 响应控制
    // 读取时保存寄存器快照，等待期间保持响应稳定。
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