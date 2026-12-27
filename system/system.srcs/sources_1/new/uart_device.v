// 硬件模块 | uart_device.v | 管理串口收发状态
`include "soc_defs.vh"

// ============================================================
// UART 外设：soc_interconnect 的 7 号目标
//
// 参数：默认 50 MHz、115200 波特率，固定 8O1，无动态配置。
// RX/TX 各 64 字节 FIFO，允许同时接收和发送。
// FIFO 使用计数区分空满，有效容量均为完整 64 字节。
//
// 地址          寄存器       访问方式
// 0x00600000    TXDATA       只写，低 8 位排入发送 FIFO。
// 0x00600004    RXDATA       只读，低 8 位返回并弹出一个字节。
// 0x00600008    STATUS       只读，状态快照。
// 0x0060000C    ERRORS       可读，写 1 清除对应错误。
// 0x00600010    LEVELS       只读，RX 数量[6:0]、TX 数量[14:8]。
// 0x00600014    BAUD         只读，返回配置波特率。
//
// STATUS：bit0 RX 非空；bit1 TX FIFO 有空位；bit2 发送完全空闲；
//         bit3 RX 满；bit4 TX 满；其他位为零。
// ERRORS：bit0 奇校验错；bit1 停止位错；bit2 RX FIFO 溢出。
// 新错误优先于同时发生的写 1 清除；坏帧不入队，满时丢弃新字节。
// TX 数量只包含排队字节，不含正在发送器中移出的字节。
//
// 所有寄存器按 4 字节对齐，写操作要求完整 32 位写使能。
// 读空 RX、写满 TX、方向错误或未定义地址均返回总线错误。
// 软件应先轮询 STATUS，正常等待不会占住总线。
//
// 读 RX 的弹出、写 TX 的入队只在请求握手时执行一次。
// 响应保存读值及错误快照，背压期间不会重复弹出或发送。
// 加扰寄存器：0x20 STATE 读状态/写 1 从开关重新置数；
// 0x24 DATA 写字符并步进 6 次/读上次结果；0x28 KEY 读同步开关；
// 0x2C COUNT 读重置密钥后处理的字符数。写 DATA 只接受 '?' 或 '@'～'~'。
// ERRORS bit3：拒绝零密钥。BTNU 稳定按下后从 SW[7:0] 重新置数。
// 不提供 IRQ、DMA、CPU 现场调试或动态流控。
// 独立程序下载由顶层 uart_loader 实现，不经过此 MMIO 软件通路。
// ============================================================

module uart_device #(
    parameter integer CLOCK_HZ = `SOC_SYS_CLK_HZ,
    parameter integer BAUD = 115200
)(
    input  wire        clk,
    input  wire        reset,
    input  wire        uart_rx,
    output wire        uart_tx,
    input  wire [7:0]  key_switches, // SW[7:0]，内部同步
    input  wire        key_button,   // BTNU，内部同步消抖

    input  wire        req_valid,
    output wire        req_ready,
    input  wire [31:0] req_addr,
    input  wire        req_write,
    input  wire [31:0] req_wdata,
    input  wire [3:0]  req_wstrb,
    output reg         rsp_valid,
    input  wire        rsp_ready,
    output wire [31:0] rsp_rdata,
    output reg         rsp_error
);
    // ========================================================
    // FIFO 与底层收发器
    // ========================================================

    reg [7:0] rx_fifo [0:63];
    reg [7:0] tx_fifo [0:63];
    reg [5:0] rx_head, rx_tail;
    reg [5:0] tx_head, tx_tail;
    reg [6:0] rx_count, tx_count;
    reg [3:0] errors;

    wire rx_byte_valid;
    wire [7:0] rx_byte_data;
    wire rx_parity_error, rx_frame_error;
    wire tx_ready;
    wire tx_pop;
    wire rx_push, rx_pop, tx_push;

    uart_rx #(.CLOCK_HZ(CLOCK_HZ), .BAUD(BAUD)) u_uart_rx (
        .clk(clk), .reset(reset), .serial_in(uart_rx),
        .byte_valid(rx_byte_valid), .byte_data(rx_byte_data),
        .parity_error(rx_parity_error), .frame_error(rx_frame_error)
    );

    uart_tx #(.CLOCK_HZ(CLOCK_HZ), .BAUD(BAUD)) u_uart_tx (
        .clk(clk), .reset(reset),
        .tx_valid(tx_count != 0), .tx_ready(tx_ready),
        .tx_data(tx_fifo[tx_head]), .serial_out(uart_tx)
    );

    assign tx_pop = !reset && (tx_count != 0) && tx_ready;

    // ========================================================
    // 密钥同步与按钮消抖，所有状态仍在系统时钟域。
    // 零密钥被拒绝，避免 LFSR 锁死在全零状态。
    // ========================================================

    (* ASYNC_REG = "TRUE" *) reg [7:0] key_meta, key_sync;
    (* ASYNC_REG = "TRUE" *) reg [1:0] button_sync;
    reg button_stable;
    reg [31:0] button_count;
    reg key_press;
    localparam integer KEY_DEBOUNCE = CLOCK_HZ / 100;
    always @(posedge clk) begin
        if(reset) begin
            key_meta<=0; key_sync<=0; button_sync<=0;
            button_stable<=0; button_count<=0; key_press<=0;
        end else begin
            key_meta<=key_switches; key_sync<=key_meta;
            button_sync<={button_sync[0],key_button}; key_press<=0;
            if(button_sync[1]==button_stable) button_count<=0;
            else if(button_count>=KEY_DEBOUNCE-1) begin
                button_stable<=button_sync[1]; button_count<=0;
                if(button_sync[1]) key_press<=1;
            end else button_count<=button_count+1;
        end
    end

    wire accept;
    wire [31:0] offset;
    reg request_error;
    wire [7:0] cipher_state, cipher_data;
    wire [31:0] cipher_count;
    wire cipher_zero_error;
    wire cipher_load, cipher_step;
    assign cipher_load = key_press ||
        (accept && !request_error && req_write && offset==32'h20);
    assign cipher_step = accept && !request_error && req_write && offset==32'h24;
    lfsr8_cipher u_cipher (
        .clk(clk),.reset(reset),.load_key(cipher_load),.key(key_sync),
        .step(cipher_step),.data_in(req_wdata[7:0]),
        .state(cipher_state),.data_out(cipher_data),.count(cipher_count),
        .zero_key_error(cipher_zero_error)
    );

    // ========================================================
    // 总线译码与请求检查
    // ========================================================

    wire address_ok;
    reg [31:0] selected_rdata;
    reg [31:0] read_data;

    assign req_ready = !reset && !rsp_valid;
    assign accept = req_valid && req_ready;
    assign offset = req_addr - `SOC_UART_BASE;
    assign address_ok =
        (req_addr >= `SOC_UART_BASE) &&
        (req_addr < (`SOC_UART_BASE + `SOC_UART_BYTES)) &&
        (req_addr[1:0] == 2'b00);

    always @(*) begin
        request_error = !address_ok ||
                        (req_write && req_wstrb != 4'b1111);
        selected_rdata = 32'd0;

        case (offset)
            32'h00: begin
                if (!req_write || (tx_count == 7'd64 && !tx_pop))
                    request_error = 1'b1;
            end
            32'h04: begin
                if (req_write || rx_count == 0) request_error = 1'b1;
                selected_rdata = {24'd0, rx_fifo[rx_head]};
            end
            32'h08: begin
                if (req_write) request_error = 1'b1;
                selected_rdata = {27'd0,
                    (tx_count == 7'd64), (rx_count == 7'd64),
                    ((tx_count == 0) && tx_ready),
                    (tx_count < 7'd64), (rx_count != 0)};
            end
            32'h0C: selected_rdata = {28'd0, errors};
            32'h10: begin
                if (req_write) request_error = 1'b1;
                selected_rdata = {17'd0, tx_count, 1'b0, rx_count};
            end
            32'h14: begin
                if (req_write) request_error = 1'b1;
                selected_rdata = BAUD;
            end
            32'h20: begin
                selected_rdata={24'd0,cipher_state};
                if(req_write && req_wdata!=32'd1) request_error=1;
            end
            32'h24: begin
                selected_rdata={24'd0,cipher_data};
                if(req_write && !((req_wdata>=32'h40 && req_wdata<=32'h7E) ||
                                 req_wdata==32'h3F)) request_error=1;
            end
            32'h28: begin
                selected_rdata={24'd0,key_sync};
                if(req_write) request_error=1;
            end
            32'h2C: begin
                selected_rdata=cipher_count;
                if(req_write) request_error=1;
            end
            default: request_error = 1'b1;
        endcase
    end

    assign rx_pop = accept && !request_error && !req_write && offset == 32'h04;
    assign tx_push = accept && !request_error && req_write && offset == 32'h00;
    assign rx_push = !reset && rx_byte_valid &&
                     ((rx_count < 7'd64) || rx_pop);

    // ========================================================
    // FIFO 指针、数量及错误标志
    // 同时入队和出队时数量保持；满队列同拍出队允许接收新字节。
    // FIFO 内容不整体复位，只清除指针和有效数量。
    // ========================================================

    always @(posedge clk) begin
        if (reset) begin
            rx_head <= 6'd0;
            rx_tail <= 6'd0;
            tx_head <= 6'd0;
            tx_tail <= 6'd0;
            rx_count <= 7'd0;
            tx_count <= 7'd0;
            errors <= 4'd0;
        end
        else begin
            if (rx_push) begin
                rx_fifo[rx_tail] <= rx_byte_data;
                rx_tail <= rx_tail + 6'd1;
            end
            if (rx_pop) rx_head <= rx_head + 6'd1;
            if (tx_push) begin
                tx_fifo[tx_tail] <= req_wdata[7:0];
                tx_tail <= tx_tail + 6'd1;
            end
            if (tx_pop) tx_head <= tx_head + 6'd1;

            case ({rx_push, rx_pop})
                2'b10: rx_count <= rx_count + 7'd1;
                2'b01: rx_count <= rx_count - 7'd1;
                default: begin end
            endcase
            case ({tx_push, tx_pop})
                2'b10: tx_count <= tx_count + 7'd1;
                2'b01: tx_count <= tx_count - 7'd1;
                default: begin end
            endcase

            if (accept && !request_error && req_write && offset == 32'h0C)
                errors <= errors & ~req_wdata[3:0];

            if(cipher_zero_error) errors[3]<=1'b1;
            if (rx_parity_error) errors[0] <= 1'b1;
            if (rx_frame_error) errors[1] <= 1'b1;
            if (rx_byte_valid && !rx_push) errors[2] <= 1'b1;
        end
    end

    // ========================================================
    // 总线响应快照
    // ========================================================

    always @(posedge clk) begin
        if (reset) begin
            rsp_valid <= 1'b0;
            rsp_error <= 1'b0;
            read_data <= 32'd0;
        end
        else if (accept) begin
            rsp_valid <= 1'b1;
            rsp_error <= request_error;
            read_data <= (!req_write && !request_error)
                ? selected_rdata : 32'd0;
        end
        else if (rsp_valid && rsp_ready) begin
            rsp_valid <= 1'b0;
            rsp_error <= 1'b0;
        end
    end

    assign rsp_rdata = (rsp_valid && !rsp_error) ? read_data : 32'd0;
endmodule
