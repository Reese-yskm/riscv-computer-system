`include "soc_defs.vh"

// ============================================================
// 固定提示音：未知命令触发一次，1 kHz、80 ms
//
// 使用系统时钟计数，不产生新时钟，不等待软件延时。
// 忙时忽略重复触发，复位立即停止；不实现音乐、录音和其他音效。
// 8 位载波约 195 kHz；静音占空比 50%，音调只作小幅占空比变化。
// Nexys A7 的 A11 必须使用开漏输出，只驱动 0 或高阻。
// 板载 3.5 mm 单声道输出需接耳机或有源音箱，本模块不占用 UART。
// ============================================================
module audio_beep #(
    parameter integer CLOCK_HZ = `SOC_SYS_CLK_HZ,
    parameter integer TONE_HZ = 1000,
    parameter integer DURATION_MS = 80
)(
    input wire clk,
    input wire reset,
    input wire start,
    output wire busy,
    output wire audio_pwm,
    output wire drive_low,
    output wire audio_sd
);
    localparam integer HALF_PERIOD = CLOCK_HZ / (2*TONE_HZ);
    localparam integer LENGTH = (CLOCK_HZ/1000)*DURATION_MS;
    reg [31:0] remaining, divider;
    reg phase;
    reg [7:0] carrier;
    // 低幅度方波：120/256 与 136/256，避免满幅度 0/3.3 V 音调。
    wire [7:0] level = busy ? (phase ? 8'd136 : 8'd120) : 8'd128;
    assign busy = remaining != 0;
    assign audio_sd = !reset; // D12：解除音频输出关闭；复位时静音。
    assign drive_low = !reset && carrier>=level;
    assign audio_pwm = (!reset && carrier>=level) ? 1'b0 : 1'bz;
    always @(posedge clk) begin
        if(reset) carrier<=0; else carrier<=carrier+1'b1;
        if(reset) begin remaining<=0; divider<=0; phase<=0; end
        else if(!busy) begin
            divider<=0; phase<=0;
            if(start) remaining<=LENGTH;
        end else begin
            remaining<=remaining-1;
            if(divider==HALF_PERIOD-1) begin divider<=0; phase<=!phase; end
            else divider<=divider+1;
        end
    end
endmodule
