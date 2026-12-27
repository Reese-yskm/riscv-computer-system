// 硬件模块 | keyboard_device.v | 维护键盘事件队列
`include "soc_defs.vh"

// ============================================================
// 键盘外设模块
// 连接 soc_interconnect 的 4 号目标。
//
// 内部结构：
// PS/2 信号 → ps2_byte_receiver → 32 项循环缓冲区 → CPU
//
// 缓冲内容是原始扫描码字节，不是 ASCII 码。
// E0、F0、Shift、方向键和 ASCII 转换由 C 驱动处理。
//
// 地址          寄存器            访问方式
// 0x00300000    head              可读写，由 CPU 更新
// 0x00300004    tail              只读，由硬件更新
// 0x00300008    错误标志          可读，写 1 清除对应标志
// 0x0030000C    缓冲区状态        只读
// 0x00300100    缓冲槽位 0        只读，低 8 位为扫描码
// ...
// 0x0030017C    缓冲槽位 31       只读，低 8 位为扫描码
//
// 错误标志：
// bit0：缓冲区溢出。
// bit1：PS/2 帧错误，包括校验、停止位或超时错误。
// 错误持续保存，直到软件写 1 清除或系统复位。
// 同周期发生清除和新错误时，新错误优先保留。
//
// 缓冲区状态：
// bit0：缓冲区为空。
// bit1：缓冲区已满。
// bit2：存在尚未清除的 PS/2 帧错误。
// bit3：存在尚未清除的溢出错误。
//
// 指针规则：
// head 指向下一个待处理字节，由 CPU 更新。
// tail 指向下一个写入槽位，由硬件更新。
// head == tail：空。
// tail + 1 == head（模 32）：满。
// 保留一个空槽，有效容量为 31 个扫描码字节。
//
// CPU 读取流程：
// 1. 读取 head、tail，判断是否有数据。
// 2. 读取 BUFFER + head * 4。
// 3. 将 head 更新为 (head + 1) % 32。
//
// 读取槽位不会自动弹出。
// 软件只能读取当前有效区间内的槽位；其他槽位可能是旧数据。
// head 可以一次前移多个槽位，但不能超过当前未读数据数量。
//
// 所有地址必须按 4 字节对齐。
// 写寄存器必须使用完整的 32 位写入。
// 写只读寄存器、非法地址或非法 head 都返回错误。
//
// 缓冲区满时丢弃新字节，保留尚未读取的数据。
// 若 CPU 同周期推进 head 腾出空间，允许写入新字节。
// ============================================================

module keyboard_device (
    input  wire        clk,
    input  wire        reset,

    input  wire        ps2_clk,    // 键盘提供的 PS/2 时钟
    input  wire        ps2_data,   // 键盘提供的 PS/2 数据

    // ========================================================
    // CPU 访问接口
    // ========================================================

    input  wire        req_valid,  // CPU 请求有效
    output wire        req_ready,  // 可以接收 CPU 请求
    input  wire [31:0] req_addr,   // 完整系统字节地址
    input  wire        req_write,  // 1：写；0：读
    input  wire [31:0] req_wdata,  // 寄存器写入值
    input  wire [3:0]  req_wstrb,  // 写寄存器必须为 4'b1111

    output reg         rsp_valid, // 本次访问响应有效
    input  wire        rsp_ready, // 互连可以接收响应
    output wire [31:0] rsp_rdata, // 返回的寄存器值或扫描码
    output reg         rsp_error  // 地址、权限或写入值错误
);

    // ========================================================
    // PS/2 字节接收模块
    // ========================================================

    wire       rx_byte_valid;     // 收到一个正确字节的脉冲
    wire [7:0] rx_byte_data;      // 接收正确的扫描码字节
    wire       rx_frame_error;    // 接收帧错误脉冲

    ps2_byte_receiver #(
        .CLOCK_HZ (`SOC_SYS_CLK_HZ)
    ) u_ps2_byte_receiver (
        .clk         (clk),
        .reset       (reset),

        .ps2_clk     (ps2_clk),
        .ps2_data    (ps2_data),

        .byte_valid  (rx_byte_valid),
        .byte_data   (rx_byte_data),
        .frame_error (rx_frame_error)
    );

    // ========================================================
    // 扫描码循环缓冲区
    // 一个硬件写端口，一个 CPU 同步读端口。
    // ========================================================

    reg [7:0] fifo [0:`KBD_FIFO_DEPTH-1];

    reg [4:0] head;                // CPU 下一次读取的位置
    reg [4:0] tail;                // 硬件下一次写入的位置

    reg overflow_sticky;          // 尚未清除的缓冲区溢出标志
    reg frame_error_sticky;       // 尚未清除的接收帧错误标志

    integer i;

    initial begin
        // 仅提供确定的上电、仿真初值。
        // 按钮复位只重置指针，不逐项清空缓冲区。
        for (i = 0; i < `KBD_FIFO_DEPTH; i = i + 1)
            fifo[i] = 8'd0;
    end

    wire [4:0] next_tail;         // tail 前移一个槽位
    wire [4:0] occupied_count;    // 当前尚未读取的字节数量
    wire [4:0] head_advance;      // CPU 本次希望消费的字节数量
    wire       fifo_empty;        // 当前缓冲区为空
    wire       fifo_full;         // 当前缓冲区已满

    assign next_tail = tail + 5'd1;

    // 5 位运算自然按模 32 回绕。
    assign occupied_count = tail - head;
    assign head_advance   = req_wdata[4:0] - head;

    assign fifo_empty = (head == tail);
    assign fifo_full  = (next_tail == head);

    // ========================================================
    // 请求握手与地址检查
    // ========================================================

    wire        accept;           // 本周期接收到 CPU 请求
    wire        address_ok;       // 请求地址合法且按字对齐
    wire [31:0] reg_offset;       // 相对于键盘外设的字节偏移
    wire        buffer_hit;       // 访问扫描码槽位
    wire [4:0]  buffer_index;     // 访问的槽位编号

    assign req_ready = !reset && !rsp_valid;

    assign accept = req_valid && req_ready;

    assign address_ok =
        (req_addr >= `SOC_KEYBOARD_BASE) &&
        (req_addr < (`SOC_KEYBOARD_BASE +
                     `SOC_KEYBOARD_BYTES)) &&
        (req_addr[1:0] == 2'b00);

    assign reg_offset = req_addr - `SOC_KEYBOARD_BASE;

    assign buffer_hit =
        (reg_offset >= `KBD_BUFFER_OFFSET) &&
        (reg_offset <
         (`KBD_BUFFER_OFFSET + `KBD_FIFO_DEPTH * 4));

    // 缓冲区起始偏移 0x100 的低 7 位为 0。
    // 每槽占 4 字节，offset[6:2] 对应槽位 0～31。
    assign buffer_index = reg_offset[6:2];

    // ========================================================
    // 寄存器译码与访问权限检查
    // ========================================================

    reg [31:0] selected_rdata;     // 当前寄存器的读取值
    reg        read_allowed;      // 当前地址允许读取
    reg        write_allowed;     // 当前地址允许写入
    reg        write_value_ok;    // 写入值合法

    wire       request_error;     // 本次请求应返回错误

    always @(*) begin
        selected_rdata = 32'd0;
        read_allowed   = 1'b0;
        write_allowed  = 1'b0;
        write_value_ok = 1'b1;

        case (reg_offset)
            `KBD_HEAD_OFFSET: begin
                selected_rdata = {27'd0, head};

                read_allowed  = 1'b1;
                write_allowed = 1'b1;

                // head 必须在 0～31，且不能越过未读数据。
                write_value_ok =
                    (req_wdata < `KBD_FIFO_DEPTH) &&
                    (head_advance <= occupied_count);
            end

            `KBD_TAIL_OFFSET: begin
                selected_rdata = {27'd0, tail};
                read_allowed  = 1'b1;
            end

            `KBD_OVERFLOW_OFFSET: begin
                selected_rdata = {
                    30'd0,
                    frame_error_sticky,
                    overflow_sticky
                };

                read_allowed  = 1'b1;
                write_allowed = 1'b1;
            end

            `KBD_STATUS_OFFSET: begin
                selected_rdata = {
                    28'd0,
                    overflow_sticky,
                    frame_error_sticky,
                    fifo_full,
                    fifo_empty
                };

                read_allowed = 1'b1;
            end

            default: begin
                // 缓冲槽位只允许读取。
                // 实际数据由下方同步读端口返回。
                if (buffer_hit)
                    read_allowed = 1'b1;
            end
        endcase
    end

    assign request_error =
        !address_ok ||
        (req_write
         ? (!write_allowed ||
            !write_value_ok ||
            (req_wstrb != 4'b1111))
         : !read_allowed);

    // ========================================================
    // CPU 指针更新与错误标志清除
    // ========================================================

    wire       update_head;       // 本次请求合法更新 head
    wire       clear_errors;      // 本次请求写错误标志寄存器
    wire [4:0] effective_head;    // 考虑本周期 CPU 更新后的 head
    wire       producer_full;     // 本周期新字节到来时没有空槽

    assign update_head =
        accept && req_write && !request_error &&
        (reg_offset == `KBD_HEAD_OFFSET);

    assign clear_errors =
        accept && req_write && !request_error &&
        (reg_offset == `KBD_OVERFLOW_OFFSET);

    // CPU 同周期消费数据时，可以立即使用释放的空间。
    assign effective_head =
        update_head ? req_wdata[4:0] : head;

    assign producer_full = (next_tail == effective_head);

    // ========================================================
    // 指针、错误标志及接收写入
    // ========================================================

    always @(posedge clk) begin
        if (reset) begin
            head               <= 5'd0;
            tail               <= 5'd0;
            overflow_sticky    <= 1'b0;
            frame_error_sticky <= 1'b0;
        end
        else begin
            if (update_head)
                head <= req_wdata[4:0];

            // 写 1 清除对应标志，写 0 不改变。
            // 其余写入位忽略。
            if (clear_errors) begin
                if (req_wdata[0])
                    overflow_sticky <= 1'b0;

                if (req_wdata[1])
                    frame_error_sticky <= 1'b0;
            end

            // 新错误优先于同周期的软件清除。
            if (rx_frame_error)
                frame_error_sticky <= 1'b1;

            if (rx_byte_valid) begin
                if (!producer_full) begin
                    fifo[tail] <= rx_byte_data;
                    tail       <= next_tail;
                end
                else begin
                    // 满时不覆盖未读数据，也不推进 tail。
                    overflow_sticky <= 1'b1;
                end
            end
        end
    end

    // ========================================================
    // 缓冲区同步读端口
    // 读取不改变 head，消费操作由软件显式提交。
    // ========================================================

    reg [7:0] buffer_read_data;    // 本次同步读取的扫描码字节

    always @(posedge clk) begin
        if (accept && !req_write &&
            !request_error && buffer_hit) begin
            buffer_read_data <= fifo[buffer_index];
        end
    end

    // ========================================================
    // CPU 响应控制
    // 响应未被接收时，保存寄存器快照和缓冲区读取结果。
    // ========================================================

    reg [31:0] register_read_data; // 本次读取的寄存器快照
    reg        response_is_read;  // 当前响应对应读操作
    reg        response_is_buffer; // 当前响应来自缓冲槽位

    always @(posedge clk) begin
        if (reset) begin
            rsp_valid          <= 1'b0;
            rsp_error          <= 1'b0;
            register_read_data <= 32'd0;
            response_is_read   <= 1'b0;
            response_is_buffer <= 1'b0;
        end
        else begin
            if (accept) begin
                rsp_valid          <= 1'b1;
                rsp_error          <= request_error;
                response_is_read   <= !req_write;
                response_is_buffer <= buffer_hit;

                if (!req_write && !request_error)
                    register_read_data <= selected_rdata;
                else
                    register_read_data <= 32'd0;
            end
            else if (rsp_valid && rsp_ready) begin
                rsp_valid          <= 1'b0;
                rsp_error          <= 1'b0;
                response_is_read   <= 1'b0;
                response_is_buffer <= 1'b0;
            end
        end
    end

    assign rsp_rdata =
        (rsp_valid && !rsp_error && response_is_read)
        ? (response_is_buffer
           ? {24'd0, buffer_read_data}
           : register_read_data)
        : 32'd0;

endmodule