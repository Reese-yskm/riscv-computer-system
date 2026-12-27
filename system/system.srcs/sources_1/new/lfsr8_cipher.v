// 硬件模块 | lfsr8_cipher.v | 生成线性反馈移位序列
// ============================================================
// 教学用 8 位 LFSR 字符加扰单元，不是安全密码算法
//
// 多项式：x^8 + x^6 + x^5 + x^4 + 1。
// 左移，反馈为 state[7]^state[5]^state[4]^state[3]。
// 每个字符使用 6 个连续比特，依次异或输入的 bit0～bit5。
// 每次先取当前 state[7]，再更新 LFSR。
//
// 字符域：输入 '?' 或 '@'～'~'，'?' 先还原为 0x7F。
// 结果高两位固定 01，结果为 0x7F 时发送 '?'。
// 重载相同密钥并重放密文，可以恢复原始文本。
//
// load_key 可来自按钮或 MMIO；零密钥拒绝加载并产生错误脉冲。
// load_key 和 step 同拍时先重载，再处理该字符。
// 数据步进和结果更新只在 step 为 1 的上升沿执行一次。
// ============================================================

module lfsr8_cipher (
    input wire clk,
    input wire reset,
    input wire load_key,
    input wire [7:0] key,
    input wire step,
    input wire [7:0] data_in,
    output reg [7:0] state,
    output reg [7:0] data_out,
    output reg [31:0] count,
    output wire zero_key_error
);
    reg [7:0] work_state;
    reg [7:0] work_data;
    integer i;

    assign zero_key_error = !reset && load_key && key==8'd0;

    always @(*) begin
        work_state = (load_key && key!=0) ? key : state;
        work_data = (data_in==8'h3F) ? 8'h7F : data_in;
        work_data[7:6] = 2'b01;
        for(i=0;i<6;i=i+1) begin
            work_data[i] = work_data[i] ^ work_state[7];
            work_state = {work_state[6:0],
                work_state[7]^work_state[5]^work_state[4]^work_state[3]};
        end
        if(work_data==8'h7F) work_data=8'h3F;
    end

    always @(posedge clk) begin
        if(reset) begin
            state<=8'h01; data_out<=8'h40; count<=0;
        end else begin
            if(load_key && key!=0) begin state<=key; count<=0; end
            if(step) begin
                state<=work_state;
                data_out<=work_data;
                count <= (load_key && key!=0) ? 32'd1 : count+32'd1;
            end
        end
    end
endmodule
