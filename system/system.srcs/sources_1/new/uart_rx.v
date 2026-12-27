// 硬件模块 | uart_rx.v | 采样串行输入
`include "soc_defs.vh"

// ============================================================
// UART 接收器：固定 8O1，默认 115200 波特率
//
// 外部输入先经过三级同步，所有采样使用同步后的电平。
// 检测下降沿后在半位处确认起始位，再逐位在中部采样。
// 短于起始位确认时间的低脉冲被忽略。
// 只有奇校验和停止位均正确时，才输出一个周期的 byte_valid。
// parity_error / frame_error 为一个周期的错误脉冲。
// 坏帧不进入上层 FIFO；错误帧后可继续接收后续正常帧。
// 不实现多数表决、自动波特率检测、中断或 BREAK 专用状态。
// ============================================================

module uart_rx #(
    parameter integer CLOCK_HZ = `SOC_SYS_CLK_HZ,
    parameter integer BAUD = 115200
)(
    input  wire       clk,
    input  wire       reset,
    input  wire       serial_in,
    output reg        byte_valid,
    output reg [7:0]  byte_data,
    output reg        parity_error,
    output reg        frame_error
);
    localparam integer BIT_CYCLES = (CLOCK_HZ + BAUD / 2) / BAUD;
    localparam integer HALF_CYCLES = BIT_CYCLES / 2;
    localparam [2:0] IDLE = 3'd0, START = 3'd1, DATA = 3'd2,
                     PARITY = 3'd3, STOP = 3'd4;

    (* ASYNC_REG = "TRUE" *) reg [2:0] rx_sync;
    reg [2:0] state;
    reg [31:0] bit_count;
    reg [2:0] bit_index;
    reg [7:0] shift_data;
    reg parity_bad;

    always @(posedge clk) begin
        if (reset) rx_sync <= 3'b111;
        else rx_sync <= {rx_sync[1:0], serial_in};
    end

    always @(posedge clk) begin
        if (reset) begin
            state        <= IDLE;
            bit_count    <= 32'd0;
            bit_index    <= 3'd0;
            shift_data   <= 8'd0;
            parity_bad   <= 1'b0;
            byte_valid   <= 1'b0;
            byte_data    <= 8'd0;
            parity_error <= 1'b0;
            frame_error  <= 1'b0;
        end
        else begin
            byte_valid   <= 1'b0;
            parity_error <= 1'b0;
            frame_error  <= 1'b0;

            case (state)
                IDLE: begin
                    if (rx_sync[2] && !rx_sync[1]) begin
                        state <= START;
                        bit_count <= HALF_CYCLES - 1;
                    end
                end

                START: begin
                    if (bit_count != 0) bit_count <= bit_count - 32'd1;
                    else if (!rx_sync[2]) begin
                        state <= DATA;
                        bit_count <= BIT_CYCLES - 1;
                        bit_index <= 3'd0;
                        parity_bad <= 1'b0;
                    end
                    else state <= IDLE;
                end

                DATA: begin
                    if (bit_count != 0) bit_count <= bit_count - 32'd1;
                    else begin
                        shift_data[bit_index] <= rx_sync[2];
                        bit_count <= BIT_CYCLES - 1;
                        if (bit_index == 3'd7) state <= PARITY;
                        else bit_index <= bit_index + 3'd1;
                    end
                end

                PARITY: begin
                    if (bit_count != 0) bit_count <= bit_count - 32'd1;
                    else begin
                        parity_bad <= !((^shift_data) ^ rx_sync[2]);
                        bit_count <= BIT_CYCLES - 1;
                        state <= STOP;
                    end
                end

                STOP: begin
                    if (bit_count != 0) bit_count <= bit_count - 32'd1;
                    else begin
                        parity_error <= parity_bad;
                        frame_error <= !rx_sync[2];
                        if (!parity_bad && rx_sync[2]) begin
                            byte_data <= shift_data;
                            byte_valid <= 1'b1;
                        end
                        state <= IDLE;
                    end
                end

                default: state <= IDLE;
            endcase
        end
    end
endmodule
