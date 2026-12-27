// 硬件模块 | gpu_device.v | 管理图形绘制请求
`include "soc_defs.vh"

// ============================================================
// 像素图形外设，互连 8 号目标
//
// 640×480 原始像素，16 个可编程 RGB444 颜色，不占用数据 RAM。
// 0x00700000：模式，完整字写 0=字符/1=图形；复位回字符模式。
// +4/+8：只读宽/高；+C：0x410，4 位索引、16 色。
// +10：只读帧计数；+40～+7C：16 个 RGB444 调色板寄存器。
// 0x00800000～0x0084AFFF：每字节一个像素，写低四位，读高四位 0。
// 全字写含四像素，字节写只更新选中像素，不使用整帧读改写。
//
// 四个 4 位 RAM bank 分别保存每四像素中的一位，便于推断 BRAM。
// CPU 和显示分别使用同步端口；显示再查调色板，共两拍延迟，
// 与原字符渲染和 VGA 同步流水相同。复位不清空像素存储。
// 单帧缓冲，无 DMA/双缓冲/硬件绘图加速，写扫描同址时可能撕裂。
// ============================================================
module gpu_device (
    input wire clk, reset,
    input wire req_valid,
    output wire req_ready,
    input wire [31:0] req_addr,
    input wire req_write,
    input wire [31:0] req_wdata,
    input wire [3:0] req_wstrb,
    output reg rsp_valid,
    input wire rsp_ready,
    output wire [31:0] rsp_rdata,
    output reg rsp_error,
    input wire [9:0] h_addr, v_addr,
    input wire vsync,
    output reg graphics_enable,
    output reg [11:0] pixel_data
);
    localparam integer WORD_COUNT=640*480/4;
    reg [11:0] palette[0:15];
    reg [31:0] frame_count;
    reg vsync_d;
    wire fb_hit=req_addr>=`SOC_GPU_FB_BASE &&
                req_addr<`SOC_GPU_FB_BASE+`SOC_GPU_FB_BYTES;
    wire control_hit=req_addr>=`SOC_GPU_BASE && req_addr<`SOC_GPU_BASE+`SOC_GPU_BYTES;
    wire [31:0] offset=req_addr-`SOC_GPU_BASE;
    wire palette_hit=control_hit && offset>=32'h40 && offset<32'h80;
    wire mode_hit=control_hit && offset==0;
    wire config_hit=control_hit && (offset==4 || offset==8 || offset==12 || offset==16);
    wire address_ok=req_addr[1:0]==0 && (fb_hit || palette_hit || mode_hit || config_hit);
    wire request_error=!address_ok ||
        (req_write && !fb_hit && (config_hit || req_wstrb!=4'hf ||
                                 (mode_hit && req_wdata[31:1]!=0)));
    assign req_ready=!reset && !rsp_valid;
    wire accept=req_valid && req_ready;
    wire access_fb=accept && !request_error && fb_hit;
    wire [31:0] fb_offset=req_addr-`SOC_GPU_FB_BASE;
    wire [16:0] cpu_word=fb_offset[18:2];
    wire display_active=h_addr<640 && v_addr<480;
    wire [18:0] pixel_index=({9'd0,v_addr}<<9)+({9'd0,v_addr}<<7)+{9'd0,h_addr};
    wire [16:0] display_word_index=display_active ? pixel_index[18:2] : 17'd0;
    reg [15:0] display_word, cpu_word_data;
    reg [1:0] display_lane;
    reg display_active_d;
    reg response_read, response_fb;
    reg [31:0] register_read;

    // ========================================================
    // 双端口像素存储，写掩码按 CPU 字节通道分别生效。
    // 上电初始化为黑，系统按钮复位保留像素但关闭图形模式。
    // ========================================================
    genvar lane;
    generate for(lane=0;lane<4;lane=lane+1) begin : banks
        (* ram_style="block" *) reg [3:0] pixels[0:WORD_COUNT-1];
        integer i;
        initial for(i=0;i<WORD_COUNT;i=i+1) pixels[i]=0;
        always @(posedge clk) begin
            if(access_fb && req_write && req_wstrb[lane])
                pixels[cpu_word]<=req_wdata[lane*8 +: 4];
            if(access_fb && !req_write)
                cpu_word_data[lane*4 +: 4]<=pixels[cpu_word];
            display_word[lane*4 +: 4]<=pixels[display_word_index];
        end
    end endgenerate

    // 帧同步只沿用现有 VGA，不引入新的时钟域。
    always @(posedge clk) begin
        if(reset) begin frame_count<=0; vsync_d<=1; end
        else begin
            vsync_d<=vsync;
            if(vsync_d && !vsync) frame_count<=frame_count+1;
        end
    end
    integer p;
    always @(posedge clk) begin
        if(reset) begin
            graphics_enable<=0;
            for(p=0;p<16;p=p+1) palette[p]<=0;
        end else if(accept && req_write && !request_error) begin
            if(mode_hit) graphics_enable<=req_wdata[0];
            if(palette_hit) palette[offset[5:2]]<=req_wdata[11:0];
        end
    end

    // 显示读一级、调色板一级；像素坐标及选择号同拍推进。
    always @(posedge clk) begin
        if(reset) begin
            display_lane<=0; display_active_d<=0; pixel_data<=0;
        end else begin
            display_lane<=pixel_index[1:0]; display_active_d<=display_active;
            pixel_data<=display_active_d ? palette[display_word[display_lane*4 +: 4]] : 12'd0;
        end
    end

    // ========================================================
    // 总线响应：所有读值在接受请求时锁存，背压期间保持。
    // ========================================================
    always @(posedge clk) begin
        if(reset) begin
            rsp_valid<=0; rsp_error<=0; response_read<=0;
            response_fb<=0; register_read<=0;
        end else if(accept) begin
            rsp_valid<=1; rsp_error<=request_error;
            response_read<=!req_write; response_fb<=fb_hit; register_read<=0;
            if(!request_error && !req_write && !fb_hit) begin
                if(palette_hit) register_read<={20'd0,palette[offset[5:2]]};
                else case(offset)
                    0: register_read<={31'd0,graphics_enable};
                    4: register_read<=640;
                    8: register_read<=480;
                    12: register_read<=32'h410;
                    16: register_read<=frame_count;
                    default: register_read<=0;
                endcase
            end
        end else if(rsp_valid && rsp_ready) begin
            rsp_valid<=0; rsp_error<=0; response_read<=0;
        end
    end
    wire [31:0] expanded_pixels={4'd0,cpu_word_data[15:12],4'd0,cpu_word_data[11:8],
                                4'd0,cpu_word_data[7:4],4'd0,cpu_word_data[3:0]};
    assign rsp_rdata=(rsp_valid && response_read && !rsp_error) ?
                    (response_fb ? expanded_pixels : register_read) : 32'd0;
endmodule
