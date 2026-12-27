// 硬件模块 | uart_tx.v | 发送串行帧
`include "soc_defs.vh"

// ============================================================
// UART 发送器：固定 8 位数据、奇校验、1 位停止位（8O1）
//
// tx_valid && tx_ready 时锁存一个字节，只发送一次。
// 空闲为高，起始位为低，数据低位先发，随后奇校验和停止位。
// 所有寄存器使用 clk 上升沿，波特率通过计数使能实现。
// 不产生新的逻辑时钟，也不直接使用外部握手线作为时钟。
// 默认 50 MHz / 115200，四舍五入后每位 434 个系统周期。
// tx_ready 在完整停止位发送完毕后才恢复，支持连续帧。
// ============================================================

module uart_tx #(
    parameter integer CLOCK_HZ = `SOC_SYS_CLK_HZ,
    parameter integer BAUD = 115200
)(
    input  wire       clk,
    input  wire       reset,
    input  wire       tx_valid,
    output wire       tx_ready,
    input  wire [7:0] tx_data,
    output reg        serial_out
);
    localparam integer BIT_CYCLES = (CLOCK_HZ + BAUD / 2) / BAUD;

    reg busy;
    reg [31:0] bit_count;
    reg [3:0] bit_index;
    reg [10:0] frame;

    assign tx_ready = !reset && !busy;

    always @(posedge clk) begin
        if (reset) begin
            busy       <= 1'b0;
            bit_count  <= 32'd0;
            bit_index  <= 4'd0;
            frame      <= 11'h7FF;
            serial_out <= 1'b1;
        end
        else if (!busy) begin
            serial_out <= 1'b1;
            if (tx_valid && tx_ready) begin
                // 异或所有数据位与校验位后为 1，即奇校验。
                frame      <= {1'b1, ~(^tx_data), tx_data, 1'b0};
                serial_out <= 1'b0;
                bit_index  <= 4'd0;
                bit_count  <= BIT_CYCLES - 1;
                busy       <= 1'b1;
            end
        end
        else if (bit_count != 0) begin
            bit_count <= bit_count - 32'd1;
        end
        else if (bit_index == 4'd10) begin
            busy       <= 1'b0;
            serial_out <= 1'b1;
        end
        else begin
            serial_out <= frame[1];
            frame      <= {1'b1, frame[10:1]};
            bit_index  <= bit_index + 4'd1;
            bit_count  <= BIT_CYCLES - 1;
        end
    end
endmodule
