// 仿真模块 | tb_display.sv | 验证字符显示
`timescale 1ns / 1ps

// ============================================================
// 显示链路集成自检
//
// 实际连接：
// text_vram、display_regs、font_rom、text_renderer、vga_ctrl。
//
// 检查：
// 1. VGA 的 800×525 扫描计数、640×480 可见坐标。
// 2. 行场同步、显示有效标志的两级延迟。
// 3. 真实字模产生的字符颜色。
// 4. 64 行循环显存映射及每行 128 字节跨度。
// 5. 右侧 10 像素背景及消隐输出。
// 6. 普通竖线光标、满行末尾光标。
// 7. 光标隐藏、移动及闪烁。
//
// 字模依赖：
// ascii_font.mem 必须作为初始化文件加入工程。
// DUT 和参考模型分别读取文件，独立计算地址与像素。
//
// 测试中的 renderer 参数 CLOCK_HZ 设置为 100，
// 使闪烁状态每 50 拍翻转一次，方便快速观察。
// clk 本身仍为 50 MHz。
// 正式 system_top 仍使用 50000000 参数，无需修改。
//
// 本测试没有 CPU、时钟 IP、按钮消抖或物理显示器。
// ============================================================

module tb_display;

    reg clk = 1'b0;
    reg reset = 1'b1;

    always #10 clk = ~clk;

    // ========================================================
    // 两个由测试平台驱动的访问端口
    // 0：字符显存；1：显示寄存器。
    // ========================================================

    reg  [1:0]  req_valid = 2'b00;
    wire [1:0]  req_ready;
    reg  [63:0] req_addr = 64'd0;
    reg  [63:0] req_wdata = 64'd0;

    wire [1:0]  rsp_valid;
    reg  [1:0]  rsp_ready = 2'b00;
    wire [63:0] rsp_rdata;
    wire [1:0]  rsp_error;

    wire [12:0] char_addr;
    wire [7:0]  char_attr;        // 与 ASCII 同拍的颜色属性
    wire [7:0]  char_data;

    wire [11:0] font_addr;
    wire [11:0] font_data;

    wire [5:0] top_row;
    wire [4:0] cursor_row;
    wire [6:0] cursor_col;
    wire       cursor_enable;
    wire       cursor_blink;

    wire [9:0] h_addr;
    wire [9:0] v_addr;
    wire [11:0] pixel_data;

    wire [3:0] vga_r;
    wire [3:0] vga_g;
    wire [3:0] vga_b;
    wire hsync;
    wire vsync;
    wire video_active;

    // 手动坐标模式用于快速检查指定光标和显存位置。
    // 完整帧检查时使用 VGA 实际输出坐标。
    reg manual_mode = 1'b0;
    reg [9:0] manual_h = 10'd0;
    reg [9:0] manual_v = 10'd0;

    wire [9:0] renderer_h =
        manual_mode ? manual_h : h_addr;

    wire [9:0] renderer_v =
        manual_mode ? manual_v : v_addr;

    text_vram u_text_vram (
        .clk   (clk),
        .reset (reset),

        .req_valid (req_valid[0]),
        .req_ready (req_ready[0]),
        .req_addr  (req_addr[31:0]),
        .req_write (1'b1),
        .req_wdata (req_wdata[31:0]),
        .req_wstrb (4'b1111),

        .rsp_valid (rsp_valid[0]),
        .rsp_ready (rsp_ready[0]),
        .rsp_rdata (rsp_rdata[31:0]),
        .rsp_error (rsp_error[0]),

        .char_addr (char_addr),
        .char_attr (char_attr),
        .char_data (char_data)
    );

    display_regs u_display_regs (
        .clk   (clk),
        .reset (reset),

        .req_valid (req_valid[1]),
        .req_ready (req_ready[1]),
        .req_addr  (req_addr[63:32]),
        .req_write (1'b1),
        .req_wdata (req_wdata[63:32]),
        .req_wstrb (4'b1111),

        .rsp_valid (rsp_valid[1]),
        .rsp_ready (rsp_ready[1]),
        .rsp_rdata (rsp_rdata[63:32]),
        .rsp_error (rsp_error[1]),

        .top_row       (top_row),
        .cursor_row    (cursor_row),
        .cursor_col    (cursor_col),
        .cursor_enable (cursor_enable),
        .cursor_blink  (cursor_blink)
    );

    font_rom #(
        .INIT_FILE ("ascii_font.mem")
    ) u_font_rom (
        .clk       (clk),
        .font_addr (font_addr),
        .font_data (font_data)
    );

    text_renderer #(
        .CLOCK_HZ (100)
    ) u_text_renderer (
        .clk   (clk),
        .reset (reset),

        .h_addr (renderer_h),
        .v_addr (renderer_v),

        .top_row       (top_row),
        .cursor_row    (cursor_row),
        .cursor_col    (cursor_col),
        .cursor_enable (cursor_enable),
        .cursor_blink  (cursor_blink),

        .char_addr (char_addr),
        .char_attr (char_attr),
        .char_data (char_data),

        .font_addr (font_addr),
        .font_data (font_data),

        .vga_data (pixel_data)
    );

    vga_ctrl u_vga_ctrl (
        .clk        (clk),
        .reset      (reset),
        .pixel_data (pixel_data),

        .h_addr (h_addr),
        .v_addr (v_addr),

        .vga_r (vga_r),
        .vga_g (vga_g),
        .vga_b (vga_b),

        .hsync (hsync),
        .vsync (vsync),
        .video_active (video_active)
    );

    // ========================================================
    // 参考显存、字模和显示状态
    // 不读取 DUT 的内部存储阵列作为预期。
    // ========================================================

    reg [7:0] expected_chars [0:8191];
    reg [7:0] expected_attrs [0:8191];
    reg [11:0] expected_font [0:4095];

    integer expected_top = 0;
    integer expected_cursor_row = 0;
    integer expected_cursor_col = 0;
    reg [1:0] expected_cursor_ctrl = 2'b11;

    integer checks = 0;
    integer errors = 0;

    reg checker_enable = 1'b0;

    task automatic check(
        input logic condition,
        input string message
    );
        begin
            checks = checks + 1;

            if (condition !== 1'b1) begin
                errors = errors + 1;

                if (errors <= 30)
                    $display(
                        "FAIL @ %0t: %s",
                        $time, message
                    );
            end
        end
    endtask

    // ========================================================
    // 独立像素参考模型
    // 使用整数除法和模运算计算行列及物理行。
    // ========================================================

    // 独立调色板模型：按位构造 RGB，编号 7 保留纯白。
    function automatic [11:0] reference_palette(input logic [3:0] color);
        integer low_level, high_level;
        integer r, g, b;
        begin
            low_level=color[3]?6:0;
            high_level=color[3]?15:12;
            r=color[0]?high_level:low_level;
            g=color[1]?high_level:low_level;
            b=color[2]?high_level:low_level;
            reference_palette=(color==7)?12'hFFF:{r[3:0],g[3:0],b[3:0]};
        end
    endfunction

    function automatic [11:0] reference_color(
        input integer x,
        input integer y,
        input logic blink_state
    );
        integer screen_row;
        integer screen_col;
        integer physical_row;
        integer character_index;
        integer glyph_x;
        integer glyph_y;

        reg [7:0] code;
        reg glyph_on;
        reg cursor_on;
        reg cursor_visible;

        begin
            reference_color = 12'h000;

            if (x >= 0 && x < 630 &&
                y >= 0 && y < 480) begin

                screen_row = y / 16;
                screen_col = x / 9;
                glyph_x = x % 9;
                glyph_y = y % 16;

                physical_row =
                    (expected_top + screen_row) % 64;

                character_index =
                    physical_row * 128 + screen_col;

                code = expected_chars[character_index];

                glyph_on =
                    expected_font[code * 16 + glyph_y][glyph_x];

                cursor_visible =
                    expected_cursor_ctrl[0] &&
                    (!expected_cursor_ctrl[1] || blink_state);

                cursor_on =
                    cursor_visible &&
                    (screen_row == expected_cursor_row) &&
                    (
                        ((expected_cursor_col < 70) &&
                         (screen_col == expected_cursor_col) &&
                         (glyph_x == 0))
                        ||
                        ((expected_cursor_col == 70) &&
                         (screen_col == 69) &&
                         (glyph_x == 8))
                    );

                if (cursor_on) reference_color = 12'hFFF;
                else if (glyph_on)
                    reference_color = reference_palette(expected_attrs[character_index][3:0]);
                else reference_color = reference_palette(expected_attrs[character_index][7:4]);
            end
        end
    endfunction

    // ========================================================
    // 独立扫描、同步延迟和闪烁参考模型
    // ========================================================

    integer ref_phase = 0; // 两个系统周期对应一个像素
    integer ref_h = 0;
    integer ref_v = 0;
    integer ref_frames = 0;

    integer ref_blink_count = 0;
    reg ref_blink_on = 1'b1;

    reg ref_hsync_d1 = 1'b1;
    reg ref_hsync_d2 = 1'b1;
    reg ref_vsync_d1 = 1'b1;
    reg ref_vsync_d2 = 1'b1;
    reg ref_active_d1 = 1'b0;
    reg ref_active_d2 = 1'b0;

    reg [11:0] ref_pixel_d1 = 12'd0;
    reg [11:0] ref_pixel_d2 = 12'd0;
    reg [7:0] ref_char_data = 8'd0;
    reg [7:0] ref_char_attr = 8'h07; // 独立属性参考，直接检测漏接与错位
    reg [11:0] ref_font_data = 12'd0;

    integer current_x;
    integer current_y;
    integer renderer_x;
    integer renderer_y;
    integer expected_char_addr;

    integer active_pixels = 0;
    integer white_pixels = 0;
    integer black_pixels = 0;

    always @(posedge clk) begin
        if (reset) begin
            ref_phase <= 0;
            ref_h <= 0;
            ref_v <= 0;
            ref_frames <= 0;

            ref_blink_count <= 0;
            ref_blink_on <= 1'b1;

            ref_hsync_d1 <= 1'b1;
            ref_hsync_d2 <= 1'b1;
            ref_vsync_d1 <= 1'b1;
            ref_vsync_d2 <= 1'b1;
            ref_active_d1 <= 1'b0;
            ref_active_d2 <= 1'b0;

            ref_pixel_d1 <= 12'd0;
            ref_pixel_d2 <= 12'd0;
            ref_char_data <= 8'd0;
            ref_char_attr <= 8'h07;
            ref_font_data <= 12'd0;

            active_pixels = 0;
            white_pixels = 0;
            black_pixels = 0;
        end
        else begin
            // 在上升沿更新前，比较当前扫描坐标。
            if (ref_h >= 144 && ref_h < 784 &&
                ref_v >= 35 && ref_v < 515) begin
                current_x = ref_h - 144;
                current_y = ref_v - 35;
            end
            else begin
                current_x = 1023;
                current_y = 1023;
            end

            if (checker_enable) begin
                check(
                    h_addr === current_x[9:0] &&
                    v_addr === current_y[9:0],
                    "VGA coordinate mismatch"
                );
            end

            renderer_x = manual_mode ? manual_h : current_x;
            renderer_y = manual_mode ? manual_v : current_y;

            expected_char_addr = 0;

            if (renderer_x < 630 && renderer_y < 480) begin
                expected_char_addr =
                    ((expected_top + renderer_y / 16) % 64)
                    * 128 + renderer_x / 9;
            end

            if (checker_enable) begin
                check(
                    char_addr === expected_char_addr[12:0],
                    "Circular VRAM address mismatch"
                );
            end

            ref_char_data <= expected_chars[expected_char_addr];
            ref_char_attr <= expected_attrs[expected_char_addr];
            ref_font_data <= expected_font[font_addr];

            ref_pixel_d1 <= reference_color(
                renderer_x, renderer_y, ref_blink_on
            );
            ref_pixel_d2 <= ref_pixel_d1;

            ref_hsync_d1 <= (ref_h >= 96);
            ref_hsync_d2 <= ref_hsync_d1;
            ref_vsync_d1 <= (ref_v >= 2);
            ref_vsync_d2 <= ref_vsync_d1;

            ref_active_d1 <=
                (ref_h >= 144 && ref_h < 784 &&
                 ref_v >= 35 && ref_v < 515);

            ref_active_d2 <= ref_active_d1;

            if (ref_blink_count == 49) begin
                ref_blink_count <= 0;
                ref_blink_on <= !ref_blink_on;
            end
            else begin
                ref_blink_count <= ref_blink_count + 1;
            end

            if (ref_phase==1) begin
                ref_phase<=0;
                if (ref_h == 799) begin
                    ref_h <= 0;

                    if (ref_v == 524) begin
                        ref_v <= 0;
                        ref_frames <= ref_frames + 1;
                    end
                    else begin
                        ref_v <= ref_v + 1;
                    end
                end
                else begin
                    ref_h <= ref_h + 1;
                end

            end else ref_phase<=ref_phase+1;

            // 等待 DUT 和参考流水寄存器完成非阻塞更新。
            #1;

            if (checker_enable) begin
                check(
                    char_data === ref_char_data,
                    "Synchronous character read mismatch"
                );

                check(
                    char_attr === ref_char_attr,
                    "Synchronous color attribute read mismatch (check VRAM output driver)"
                );

                check(
                    font_data === ref_font_data,
                    "Synchronous font read mismatch"
                );

                check(
                    pixel_data === ref_pixel_d2,
                    "Renderer color or two-stage alignment mismatch"
                );

                check(
                    hsync === ref_hsync_d2 &&
                    vsync === ref_vsync_d2 &&
                    video_active === ref_active_d2,
                    "VGA sync or active delay mismatch"
                );

                check(
                    {vga_r, vga_g, vga_b} ===
                    (ref_active_d2 ? ref_pixel_d2 : 12'h000),
                    "VGA RGB or blanking mismatch"
                );

                if (!manual_mode && ref_active_d2) begin
                    active_pixels = active_pixels + 1;

                    if ({vga_r, vga_g, vga_b} == 12'hFFF)
                        white_pixels = white_pixels + 1;

                    if ({vga_r, vga_g, vga_b} == 12'h000)
                        black_pixels = black_pixels + 1;
                end
            end
        end
    end

    realtime previous_line_edge=0;
    integer line_period_checks=0;
    always @(posedge hsync) begin
        if (!reset && previous_line_edge!=0 && line_period_checks<8) begin
            check(($realtime-previous_line_edge>=31999.9) &&
                  ($realtime-previous_line_edge<=32000.1),
                  "Physical VGA line period must remain 32 us at 50 MHz");
            line_period_checks=line_period_checks+1;
        end
        if (!reset) previous_line_edge=$realtime;
    end

    // ========================================================
    // 写入任务
    // 更新显示内容时暂时关闭像素比较，避开读写碰撞。
    // 修改完成并等待流水线稳定后，再恢复比较。
    // ========================================================

    task automatic write_device(
        input integer target,
        input [31:0] address,
        input [31:0] value
    );
        integer offset;
        begin
            @(negedge clk);
            checker_enable = 1'b0;

            req_addr[target*32 +: 32] = address;
            req_wdata[target*32 +: 32] = value;
            req_valid[target] = 1'b1;
            rsp_ready[target] = 1'b0;

            do begin
                @(posedge clk);
            end while (!req_ready[target]);

            @(negedge clk);
            req_valid[target] = 1'b0;
            rsp_ready[target] = 1'b1;

            while (!rsp_valid[target])
                @(negedge clk);

            check(
                rsp_error[target] === 1'b0,
                "Display setup write failed"
            );

            @(posedge clk);
            @(negedge clk);
            rsp_ready[target] = 1'b0;

            if (target == 0) begin
                offset = address - 32'h0020_0000;

                if (offset>=8192) begin
                    offset=offset-8192;
                    expected_attrs[offset + 0] = value[7:0];
                    expected_attrs[offset + 1] = value[15:8];
                    expected_attrs[offset + 2] = value[23:16];
                    expected_attrs[offset + 3] = value[31:24];
                end else begin
                    expected_chars[offset + 0] = value[7:0];
                    expected_chars[offset + 1] = value[15:8];
                    expected_chars[offset + 2] = value[23:16];
                    expected_chars[offset + 3] = value[31:24];
                    expected_attrs[offset + 0] = 7;
                    expected_attrs[offset + 1] = 7;
                    expected_attrs[offset + 2] = 7;
                    expected_attrs[offset + 3] = 7;
                end
            end
            else begin
                case (address - 32'h0021_0000)
                    0:  expected_top = value;
                    4:  expected_cursor_row = value;
                    8:  expected_cursor_col = value;
                    12: expected_cursor_ctrl = value[1:0];
                endcase
            end

            repeat (3)
                @(posedge clk);

            #2;
            checker_enable = 1'b1;
        end
    endtask

    task automatic sample_pixel(
        input integer x,
        input integer y,
        input [11:0] expected_value
    );
        begin
            @(negedge clk);
            manual_mode = 1'b1;
            manual_h = x;
            manual_v = y;

            repeat (3)
                @(posedge clk);

            #2;

            check(
                pixel_data === expected_value,
                $sformatf(
                    "Pixel (%0d,%0d): expected=%03x actual=%03x",
                    x, y, expected_value, pixel_data
                )
            );
        end
    endtask

    // ========================================================
    // 主测试
    // ========================================================

    integer fd;
    integer i;
    integer on_count;
    integer off_count;
    integer color_group, px, py;
    reg [31:0] color_word;

    reg [7:0] character_a;
    reg [7:0] character_b;
    reg [7:0] character_c;
    reg [31:0] row_word;

    initial begin
        for (i = 0; i < 8192; i = i + 1) begin
            expected_chars[i] = 8'h20;
            expected_attrs[i] = 8'h07;
        end

        fd = $fopen("ascii_font.mem", "r");

        if (fd == 0)
            $fatal(1, "ascii_font.mem was not found");

        $fclose(fd);
        $readmemh("ascii_font.mem", expected_font);

        repeat (6)
            @(negedge clk);

        reset = 1'b0;

        $display("CASE: prepare 64 physical rows");

        // 每行开头使用不同字符，方便发现物理行映射错误。
        // 第 68、69 列写入字符，第 70、71 字节写入干扰值，
        // 确认保留字节不会显示在右侧背景区域。
        for (i = 0; i < 64; i = i + 1) begin
            character_a = 8'h41 + (i % 26);
            character_b = 8'h61 + (i % 26);
            character_c = 8'h30 + (i % 10);

            row_word = {
                8'h20,
                character_c,
                character_b,
                character_a
            };

            write_device(
                0, 32'h0020_0000 + i * 128, row_word
            );

            write_device(
                0, 32'h0020_0000 + i * 128 + 68,
                32'h5251_215A
            );
        end

        // 首行从物理第 63 行开始，下一屏幕行应回绕到物理第 0 行。
        write_device(1, 32'h0021_0000, 63);
        write_device(1, 32'h0021_000C, 0);

        $display("CASE: full-frame timing, font and row mapping");

        // 初始化在第一帧可见区域开始前完成。
        check(
            ref_frames == 0 && ref_v < 35,
            "Setup must finish before first active frame"
        );

        wait (ref_frames == 1);
        @(negedge clk);

        check(line_period_checks==8,"Independent VGA line-period checks completed");
        check(
            active_pixels == 2 * 640 * 480,
            "A frame must contain 640x480 pixels held for two system cycles"
        );

        check(white_pixels > 0, "Frame must contain visible glyphs");
        check(black_pixels > 0, "Frame must contain background");

        $display(
            "Frame pixels: active=%0d white=%0d black=%0d",
            active_pixels, white_pixels, black_pixels
        );

        $display("CASE: steady cursor");

        write_device(1, 32'h0021_0004, 2);
        write_device(1, 32'h0021_0008, 10);
        write_device(1, 32'h0021_000C, 1);

        // 第 10 列是空格，只应出现光标竖线。
        sample_pixel(90, 32, 12'hFFF);
        sample_pixel(90, 47, 12'hFFF);
        sample_pixel(91, 32, 12'h000);

        $display("CASE: cursor movement");

        write_device(1, 32'h0021_0004, 3);
        write_device(1, 32'h0021_0008, 20);

        sample_pixel(180, 48, 12'hFFF);
        sample_pixel(90, 32, 12'h000);

        $display("CASE: end-of-line cursor and margins");

        write_device(1, 32'h0021_0004, 2);
        write_device(1, 32'h0021_0008, 70);

        sample_pixel(629, 32, 12'hFFF);
        sample_pixel(630, 32, 12'h000);
        sample_pixel(639, 32, 12'h000);
        sample_pixel(0, 480, 12'h000);

        $display("CASE: cursor hidden");

        write_device(1, 32'h0021_0008, 10);
        write_device(1, 32'h0021_000C, 0);

        sample_pixel(90, 32, 12'h000);

        $display("CASE: cursor blinking");

        write_device(1, 32'h0021_000C, 3);

        @(negedge clk);
        manual_mode = 1'b1;
        manual_h = 90;
        manual_v = 32;

        repeat (3)
            @(posedge clk);

        on_count = 0;
        off_count = 0;

        repeat (120) begin
            @(posedge clk);
            #2;

            if (pixel_data === 12'hFFF)
                on_count = on_count + 1;
            else if (pixel_data === 12'h000)
                off_count = off_count + 1;
            else
                check(1'b0, "Unexpected blinking pixel color");
        end

        check(on_count >= 20, "Blink must include visible interval");
        check(off_count >= 20, "Blink must include hidden interval");

        $display("CASE: explicit circular-row checks");

        write_device(1, 32'h0021_000C, 0);

        @(negedge clk);
        manual_h = 0;
        manual_v = 0;

        repeat (3)
            @(posedge clk);

        #2;

        // 物理第 63 行：'A' + 63 % 26 = 'L'。
        check(char_data === 8'h4C,
              "Screen row 0 must map to physical row 63");

        @(negedge clk);
        manual_v = 16;

        repeat (3)
            @(posedge clk);

        #2;

        check(char_data === 8'h41,
              "Screen row 1 must wrap to physical row 0");

        @(negedge clk);
        manual_v = 464;

        repeat (3)
            @(posedge clk);

        #2;

        // (63 + 29) % 64 = 28，'A' + 28 % 26 = 'C'。
        check(char_data === 8'h43,
              "Screen row 29 must map to physical row 28");

        write_device(1, 32'h0021_0000, 0);

        @(negedge clk);
        manual_v = 0;

        repeat (3)
            @(posedge clk);

        #2;

        check(char_data === 8'h41,
              "Changing top row must change character mapping");

        $display("CASE: independent per-character foreground/background and pipeline");
        write_device(0,32'h00200000,32'h44434241);
        for(color_group=0;color_group<4;color_group=color_group+1) begin
            for(i=0;i<4;i=i+1)
                color_word[i*8 +: 8]=((15-color_group*4-i)<<4)|(color_group*4+i);
            write_device(0,32'h00202000,color_word);
            for(py=0;py<16;py=py+1)
                for(px=0;px<36;px=px+1)
                    sample_pixel(px,py,reference_color(px,py,1'b1));
            sample_pixel(630,0,12'h000);
        end
        // 光标覆盖彩色背景，仍为白色；属性沿循环行映射移动。
        write_device(1,32'h0021000C,1);
        write_device(1,32'h00210004,0);
        write_device(1,32'h00210008,0);
        sample_pixel(0,0,12'hFFF);
        write_device(1,32'h0021000C,0);
        write_device(0,32'h00203F80,32'h06030201);
        write_device(1,32'h00210000,63);
        for(px=0;px<36;px=px+1)
            sample_pixel(px,3,reference_color(px,3,1'b1));
        // 旧字符写入应恢复白色属性，颜色写入不得修改 ASCII。
        write_device(1,32'h00210000,0);
        write_device(0,32'h00200000,32'h44434241);
        check(char_attr==7,"legacy character write resets color");

        $display("----------------------------------------");
        $display("Checks: %0d Errors: %0d", checks, errors);

        if (errors == 0)
            $display("RESULT: PASS");
        else
            $display("RESULT: FAIL");

        $finish;
    end

    initial begin
        #40_000_000;
        $fatal(1, "Global simulation timeout");
    end

endmodule