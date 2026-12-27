// 硬件模块 | ps2_byte_receiver.v | 接收并校验 PS/2 字节
`include "soc_defs.vh"

// ============================================================
// PS/2 字节接收模块
//
// 功能：
// 1. 将 PS/2 时钟和数据同步到系统时钟域。
// 2. 在检测到 PS/2 时钟下降沿时采样。
// 3. 检查起始位、奇校验位和停止位。
// 4. 将接收正确的扫描码字节交给上层模块。
//
// PS/2 帧格式：
// 起始位  数据位 bit0～bit7  奇校验位  停止位
//   0        低位先传输        odd       1
//
// 输出：
// byte_valid：一个系统时钟周期的有效脉冲。
// byte_data ：接收正确的原始扫描码字节。
// frame_error：校验、停止位或接收超时错误脉冲。
//
// 本模块不处理 E0、F0、Shift，不进行 ASCII 转换，
// 也不保存多个字节；缓冲由 keyboard_device 负责。
//
// 本模块只接收设备发送的数据，不实现主机发送命令。
// ============================================================

module ps2_byte_receiver #(
    parameter integer CLOCK_HZ = `SOC_SYS_CLK_HZ
)(
    input  wire       clk,
    input  wire       reset,

    input  wire       ps2_clk,    // 键盘提供的 PS/2 时钟
    input  wire       ps2_data,   // 键盘提供的 PS/2 数据

    output reg        byte_valid, // 接收成功脉冲，持续一拍
    output reg  [7:0] byte_data,  // 正确接收的扫描码字节
    output reg        frame_error // 帧错误脉冲，持续一拍
);

    // ========================================================
    // 异步输入同步
    // 初值为 1，对应 PS/2 总线空闲电平。
    // ========================================================

    (* ASYNC_REG = "TRUE" *)
    reg [2:0] ps2_clk_sync;       // PS/2 时钟同步寄存器

    (* ASYNC_REG = "TRUE" *)
    reg [2:0] ps2_data_sync;      // PS/2 数据同步寄存器

    always @(posedge clk) begin
        if (reset) begin
            ps2_clk_sync  <= 3'b111;
            ps2_data_sync <= 3'b111;
        end
        else begin
            ps2_clk_sync  <= {ps2_clk_sync[1:0], ps2_clk};
            ps2_data_sync <= {ps2_data_sync[1:0], ps2_data};
        end
    end

    wire ps2_falling;            // 检测到同步后的 PS/2 下降沿
    wire sampled_data;           // 用于当前采样的数据电平

    assign ps2_falling =
        ps2_clk_sync[2] && !ps2_clk_sync[1];

    assign sampled_data = ps2_data_sync[2];

    // ========================================================
    // 接收超时
    // 接收过程中连续 2 ms 没有下降沿，就放弃当前帧。
    // 防止连接中断或不完整帧导致接收状态一直停留。
    //
    // 50 MHz 下，2 ms 对应 100000 个系统时钟周期。
    // 这里统计的是相邻采样沿之间的等待时间，
    // 不是限制整个帧必须在此计数范围内接收完毕。
    // ========================================================

    localparam integer TIMEOUT_CYCLES = CLOCK_HZ / 500;

    reg [31:0] timeout_count;    // 当前帧等待下一个采样沿的周期数

    // ========================================================
    // 帧接收状态
    // 起始位确认后：
    // bit_index 0～7：接收八个数据位
    // bit_index 8  ：接收奇校验位
    // bit_index 9  ：接收停止位并检查整帧
    // ========================================================

    reg       receiving;         // 正在接收一个帧
    reg [3:0] bit_index;         // 起始位之后的当前位编号
    reg [7:0] data_buffer;       // 当前帧的数据位
    reg       parity_bit;        // 当前帧的奇校验位

    always @(posedge clk) begin
        if (reset) begin
            receiving    <= 1'b0;
            bit_index    <= 4'd0;
            data_buffer  <= 8'd0;
            parity_bit   <= 1'b0;
            timeout_count <= 32'd0;

            byte_valid   <= 1'b0;
            byte_data    <= 8'd0;
            frame_error  <= 1'b0;
        end
        else begin
            // 有效和错误信号默认只保持一个周期。
            byte_valid  <= 1'b0;
            frame_error <= 1'b0;

            if (!receiving) begin
                timeout_count <= 32'd0;

                // 空闲状态只接受值为 0 的起始位。
                if (ps2_falling && !sampled_data) begin
                    receiving   <= 1'b1;
                    bit_index   <= 4'd0;
                    data_buffer <= 8'd0;
                    parity_bit  <= 1'b0;
                end
            end
            else if (ps2_falling) begin
                // 收到下一个采样沿，重新计算等待时间。
                timeout_count <= 32'd0;

                if (bit_index < 4'd8) begin
                    // PS/2 数据低位先传输。
                    data_buffer[bit_index] <= sampled_data;
                    bit_index <= bit_index + 4'd1;
                end
                else if (bit_index == 4'd8) begin
                    parity_bit <= sampled_data;
                    bit_index  <= 4'd9;
                end
                else begin
                    // 最后一位是停止位，处理完后返回空闲。
                    receiving <= 1'b0;
                    bit_index <= 4'd0;

                    // 停止位必须为 1。
                    // 数据位与校验位异或结果为 1，表示奇校验正确。
                    if (sampled_data &&
                        ((^{parity_bit, data_buffer}) == 1'b1)) begin
                        byte_data  <= data_buffer;
                        byte_valid <= 1'b1;
                    end
                    else begin
                        // 错误帧不产生 byte_valid，不交给上层。
                        frame_error <= 1'b1;
                    end
                end
            end
            else if (timeout_count >= TIMEOUT_CYCLES - 1) begin
                // 帧未收完但等待超时，放弃当前帧。
                receiving     <= 1'b0;
                bit_index     <= 4'd0;
                timeout_count <= 32'd0;
                frame_error   <= 1'b1;
            end
            else begin
                timeout_count <= timeout_count + 32'd1;
            end
        end
    end

endmodule