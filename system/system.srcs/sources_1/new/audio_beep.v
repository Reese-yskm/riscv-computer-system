// 硬件模块 | audio_beep.v | 输出短音效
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
    input wire [2:0] sound,
    output wire busy,
    output wire audio_pwm,
    output wire drive_low,
    output wire audio_sd
);
    localparam integer MS = CLOCK_HZ / 1000;
    localparam integer LEGACY_PERIOD = CLOCK_HZ / (2*TONE_HZ);
    reg [31:0] remaining, divider;
    reg [2:0] effect;
    reg phase;
    reg [7:0] carrier;
    reg [31:0] duration, period;
    reg [7:0] gain;

    always @* begin
        case(sound)
            1: duration=MS*85;
            2: duration=MS*440;
            3: duration=MS*48;
            4: duration=MS*78;
            5: duration=MS*105;
            default: duration=MS*DURATION_MS;
        endcase
        period=LEGACY_PERIOD;
        gain=8;
        case(effect)
            1: begin
                period=remaining>MS*66 ? CLOCK_HZ/1800 : CLOCK_HZ/840;
                gain=remaining>MS*66 ? 16 : (remaining>MS*22 ? 8 : 3);
            end
            2: begin
                if(remaining>MS*330) period=CLOCK_HZ/1046;
                else if(remaining>MS*226) period=CLOCK_HZ/1318;
                else if(remaining>MS*124) period=CLOCK_HZ/1568;
                else period=CLOCK_HZ/2092;
                gain=remaining<=MS*24 ? 3 : 10;
            end
            3: begin period=CLOCK_HZ/3300;gain=remaining>MS*16?9:3;end
            4: begin period=CLOCK_HZ/520;gain=remaining>MS*22?9:3;end
            5: begin period=remaining>MS*57?CLOCK_HZ/840:CLOCK_HZ/550;gain=5;end
            default: begin end
        endcase
    end

    wire [7:0] level = busy ? (phase ? 8'd128 + gain : 8'd128 - gain) : 8'd128;
    assign busy = remaining != 0;
    assign audio_sd = !reset;
    assign drive_low = !reset && carrier >= level;
    assign audio_pwm = drive_low ? 1'b0 : 1'bz;

    always @(posedge clk) begin
        if(reset) carrier<=0; else carrier<=carrier+1'b1;
        if(reset) begin
            remaining<=0;divider<=0;phase<=0;effect<=0;
        end else if(start && (!busy || sound==2 || sound==7)) begin
            remaining<=sound==7 ? 0 : duration;
            divider<=0;phase<=0;effect<=sound;
        end else if(busy) begin
            remaining<=remaining-1;
            if(divider>=period-1) begin divider<=0;phase<=!phase;end
            else divider<=divider+1;
        end
    end
endmodule
