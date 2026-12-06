`include "soc_defs.vh"

// ============================================================
// 计算机系统板级顶层
//
// 开发板：Nexys A7-100T
// FPGA：xc7a100tcsg324-1
// 工具：Vivado 2020.2
//
// 时钟：
// 板载 100 MHz 经 Clocking Wizard 生成 25 MHz。
// CPU、互连、存储器、外设及 VGA 均使用同一系统时钟。
//
// 复位：
// BTNC 为高电平按下的复位按钮。
// clock_reset 完成按钮同步、消抖及系统复位管理。
// 按钮不直接复位时钟 IP。
//
// 系统结构：
// CPU 取指接口直接连接 instruction_mem 的取指端口。
// CPU 数据接口连接 soc_interconnect，再访问七个目标。
//
// 目标编号：
// 0：程序存储器的数据读端口
// 1：数据 RAM
// 2：字符显存
// 3：显示控制寄存器
// 4：键盘
// 5：GPIO
// 6：定时器
//
// 基础地址表：
// 0x00000000～0x0000FFFF：64 KiB 程序及只读启动镜像。
// 0x00100000～0x0011FFFF：128 KiB 数据 RAM。
// 0x00200000～0x00201FFF：8 KiB 字符显存。
// 0x00210000～0x00210FFF：显示控制寄存器。
// 0x00300000～0x00300FFF：键盘。
// 0x00400000～0x00400FFF：GPIO。
// 0x00500000～0x00500FFF：定时器。
//
// 显示：
// 640×480 像素，70 列×30 行字符，每格 9×16。
// 字符显存缓存 64 个物理行，每行跨度 128 字节。
// 软件通过起始行和光标寄存器控制滚屏与光标位置。
// 文本编辑、清屏、命令解释均由 CPU 上的 C 软件负责。
//
// 初始化文件：
// PROGRAM_INIT_FILE：软件生成的程序及启动镜像。
// FONT_INIT_FILE：ASCII 字模文件。
// 使用可移植文件名，不写死本机绝对路径。
// 初始化文件必须加入工程并随仓库提供。
//
// PROGRAM_INIT_FILE 暂时为空时，程序 ROM 仅填充 NOP。
// 此时没有终端程序，不能据此进行完整功能演示。
// 软件编译流程完成后，再设置真实的程序初始化文件。
//
// 调试：
// CPU 停止原因、错误地址、提交信息保留为内部连线。
// LED 全部由 GPIO 软件寄存器控制，不与诊断信号混用。
// ============================================================

module system_top #(
    parameter PROGRAM_INIT_FILE = "instruction.mem",
    parameter FONT_INIT_FILE    = "ascii_font.mem"
)(
    input  wire        CLK100MHZ, // 板载 100 MHz 时钟
    input  wire        BTNC,      // 中间按钮，高电平按下

    input  wire [15:0] SW,        // 板载拨码开关
    output wire [15:0] LED,       // 板载 LED

    input  wire        PS2_CLK,   // 键盘时钟输入
    input  wire        PS2_DATA,  // 键盘数据输入

    output wire [3:0]  VGA_R,     // VGA 红色分量
    output wire [3:0]  VGA_G,     // VGA 绿色分量
    output wire [3:0]  VGA_B,     // VGA 蓝色分量
    output wire        VGA_HS,    // VGA 行同步，低有效
    output wire        VGA_VS     // VGA 场同步，低有效
);

    // ========================================================
    // 目标编号
    // 与 soc_interconnect 中的编号保持一致。
    // ========================================================

    localparam integer TARGET_IMEM    = 0;
    localparam integer TARGET_DMEM    = 1;
    localparam integer TARGET_VRAM    = 2;
    localparam integer TARGET_DISPLAY = 3;
    localparam integer TARGET_KBD     = 4;
    localparam integer TARGET_GPIO    = 5;
    localparam integer TARGET_TIMER   = 6;

    // ========================================================
    // 系统时钟与复位
    // ========================================================

    wire sys_clk;                 // 25 MHz 系统时钟
    wire sys_reset;               // 高电平有效系统复位
    wire clock_locked;            // 时钟 IP 锁定状态

    clock_reset u_clock_reset (
        .CLK100MHZ  (CLK100MHZ),
        .reset_btn  (BTNC),

        .sys_clk    (sys_clk),
        .sys_reset  (sys_reset),
        .clock_locked (clock_locked)
    );

    // ========================================================
    // CPU 取指总线
    // ========================================================

    wire        if_req_valid;
    wire        if_req_ready;
    wire [31:0] if_req_addr;

    wire        if_rsp_valid;
    wire        if_rsp_ready;
    wire [31:0] if_rsp_rdata;
    wire        if_rsp_error;

    // ========================================================
    // CPU 数据总线
    // ========================================================

    wire        cpu_req_valid;
    wire        cpu_req_ready;
    wire [31:0] cpu_req_addr;
    wire        cpu_req_write;
    wire [31:0] cpu_req_wdata;
    wire [3:0]  cpu_req_wstrb;

    wire        cpu_rsp_valid;
    wire        cpu_rsp_ready;
    wire [31:0] cpu_rsp_rdata;
    wire        cpu_rsp_error;

    // ========================================================
    // CPU 诊断与提交观察信号
    // 当前仅作为内部连线，后续可接调试模块。
    // ========================================================

    wire        cpu_halted;
    wire [3:0]  cpu_fault_cause;
    wire [31:0] cpu_fault_pc;
    wire [31:0] cpu_fault_value;

    wire        cpu_commit_valid;
    wire [31:0] cpu_commit_pc;
    wire [31:0] cpu_commit_instr;

    cpu_core u_cpu_core (
        .clk            (sys_clk),
        .reset          (sys_reset),

        .if_req_valid   (if_req_valid),
        .if_req_ready   (if_req_ready),
        .if_req_addr    (if_req_addr),

        .if_rsp_valid   (if_rsp_valid),
        .if_rsp_ready   (if_rsp_ready),
        .if_rsp_rdata   (if_rsp_rdata),
        .if_rsp_error   (if_rsp_error),

        .data_req_valid (cpu_req_valid),
        .data_req_ready (cpu_req_ready),
        .data_req_addr  (cpu_req_addr),
        .data_req_write (cpu_req_write),
        .data_req_wdata (cpu_req_wdata),
        .data_req_wstrb (cpu_req_wstrb),

        .data_rsp_valid (cpu_rsp_valid),
        .data_rsp_ready (cpu_rsp_ready),
        .data_rsp_rdata (cpu_rsp_rdata),
        .data_rsp_error (cpu_rsp_error),

        .halted         (cpu_halted),
        .fault_cause    (cpu_fault_cause),
        .fault_pc       (cpu_fault_pc),
        .fault_value    (cpu_fault_value),

        .commit_valid   (cpu_commit_valid),
        .commit_pc      (cpu_commit_pc),
        .commit_instr   (cpu_commit_instr)
    );

    // ========================================================
    // 七组目标接口的拼接总线
    //
    // 第 i 个目标：
    // valid、ready、write、error 使用 [i]。
    // 地址和数据使用 [i*32 +: 32]。
    // 字节写使能使用 [i*4 +: 4]。
    // ========================================================

    wire [6:0]   dev_req_valid;
    wire [6:0]   dev_req_ready;
    wire [223:0] dev_req_addr;
    wire [6:0]   dev_req_write;
    wire [223:0] dev_req_wdata;
    wire [27:0]  dev_req_wstrb;

    wire [6:0]   dev_rsp_valid;
    wire [6:0]   dev_rsp_ready;
    wire [223:0] dev_rsp_rdata;
    wire [6:0]   dev_rsp_error;

    soc_interconnect #(
        .SLAVE_ENABLE (7'b1111111)
    ) u_soc_interconnect (
        .clk           (sys_clk),
        .reset         (sys_reset),

        .cpu_req_valid (cpu_req_valid),
        .cpu_req_ready (cpu_req_ready),
        .cpu_req_addr  (cpu_req_addr),
        .cpu_req_write (cpu_req_write),
        .cpu_req_wdata (cpu_req_wdata),
        .cpu_req_wstrb (cpu_req_wstrb),

        .cpu_rsp_valid (cpu_rsp_valid),
        .cpu_rsp_ready (cpu_rsp_ready),
        .cpu_rsp_rdata (cpu_rsp_rdata),
        .cpu_rsp_error (cpu_rsp_error),

        .dev_req_valid (dev_req_valid),
        .dev_req_ready (dev_req_ready),
        .dev_req_addr  (dev_req_addr),
        .dev_req_write (dev_req_write),
        .dev_req_wdata (dev_req_wdata),
        .dev_req_wstrb (dev_req_wstrb),

        .dev_rsp_valid (dev_rsp_valid),
        .dev_rsp_ready (dev_rsp_ready),
        .dev_rsp_rdata (dev_rsp_rdata),
        .dev_rsp_error (dev_rsp_error)
    );

    // ========================================================
    // 程序存储器
    // 第一读端口连接 CPU 取指。
    // 第二读端口连接互连 0 号目标。
    // ========================================================

    instruction_mem #(
        .INIT_FILE (PROGRAM_INIT_FILE)
    ) u_instruction_mem (
        .clk   (sys_clk),
        .reset (sys_reset),

        .if_req_valid (if_req_valid),
        .if_req_ready (if_req_ready),
        .if_req_addr  (if_req_addr),

        .if_rsp_valid (if_rsp_valid),
        .if_rsp_ready (if_rsp_ready),
        .if_rsp_rdata (if_rsp_rdata),
        .if_rsp_error (if_rsp_error),

        .data_req_valid (dev_req_valid[TARGET_IMEM]),
        .data_req_ready (dev_req_ready[TARGET_IMEM]),
        .data_req_addr  (dev_req_addr[TARGET_IMEM*32 +: 32]),
        .data_req_write (dev_req_write[TARGET_IMEM]),
        .data_req_wdata (dev_req_wdata[TARGET_IMEM*32 +: 32]),
        .data_req_wstrb (dev_req_wstrb[TARGET_IMEM*4 +: 4]),

        .data_rsp_valid (dev_rsp_valid[TARGET_IMEM]),
        .data_rsp_ready (dev_rsp_ready[TARGET_IMEM]),
        .data_rsp_rdata (dev_rsp_rdata[TARGET_IMEM*32 +: 32]),
        .data_rsp_error (dev_rsp_error[TARGET_IMEM])
    );

    // ========================================================
    // 1 号目标：数据 RAM
    // ========================================================

    data_mem u_data_mem (
        .clk   (sys_clk),
        .reset (sys_reset),

        .req_valid (dev_req_valid[TARGET_DMEM]),
        .req_ready (dev_req_ready[TARGET_DMEM]),
        .req_addr  (dev_req_addr[TARGET_DMEM*32 +: 32]),
        .req_write (dev_req_write[TARGET_DMEM]),
        .req_wdata (dev_req_wdata[TARGET_DMEM*32 +: 32]),
        .req_wstrb (dev_req_wstrb[TARGET_DMEM*4 +: 4]),

        .rsp_valid (dev_rsp_valid[TARGET_DMEM]),
        .rsp_ready (dev_rsp_ready[TARGET_DMEM]),
        .rsp_rdata (dev_rsp_rdata[TARGET_DMEM*32 +: 32]),
        .rsp_error (dev_rsp_error[TARGET_DMEM])
    );

    // ========================================================
    // 显示链路内部信号
    // ========================================================

    wire [12:0] char_addr;        // renderer 生成的显存字节索引
    wire [7:0]  char_data;        // 显存读出的 ASCII 码

    wire [11:0] font_addr;        // 字模地址
    wire [11:0] font_data;        // 字模一行点阵

    wire [5:0] top_row;           // 首个显示物理行
    wire [4:0] cursor_row;        // 光标屏幕行
    wire [6:0] cursor_col;        // 光标列
    wire       cursor_enable;     // 光标显示使能
    wire       cursor_blink;      // 光标闪烁使能

    wire [9:0]  h_addr;           // 未延迟的像素横坐标
    wire [9:0]  v_addr;           // 未延迟的像素纵坐标
    wire [11:0] pixel_data;       // renderer 输出的像素颜色
    wire        video_active;     // 对齐后的显示有效标志

    // ========================================================
    // 2 号目标：字符显存
    // CPU 端口连接互连，显示端口连接 renderer。
    // ========================================================

    text_vram u_text_vram (
        .clk   (sys_clk),
        .reset (sys_reset),

        .req_valid (dev_req_valid[TARGET_VRAM]),
        .req_ready (dev_req_ready[TARGET_VRAM]),
        .req_addr  (dev_req_addr[TARGET_VRAM*32 +: 32]),
        .req_write (dev_req_write[TARGET_VRAM]),
        .req_wdata (dev_req_wdata[TARGET_VRAM*32 +: 32]),
        .req_wstrb (dev_req_wstrb[TARGET_VRAM*4 +: 4]),

        .rsp_valid (dev_rsp_valid[TARGET_VRAM]),
        .rsp_ready (dev_rsp_ready[TARGET_VRAM]),
        .rsp_rdata (dev_rsp_rdata[TARGET_VRAM*32 +: 32]),
        .rsp_error (dev_rsp_error[TARGET_VRAM]),

        .char_addr (char_addr),
        .char_data (char_data)
    );

    // ========================================================
    // 3 号目标：显示控制寄存器
    // ========================================================

    display_regs u_display_regs (
        .clk   (sys_clk),
        .reset (sys_reset),

        .req_valid (dev_req_valid[TARGET_DISPLAY]),
        .req_ready (dev_req_ready[TARGET_DISPLAY]),
        .req_addr  (dev_req_addr[TARGET_DISPLAY*32 +: 32]),
        .req_write (dev_req_write[TARGET_DISPLAY]),
        .req_wdata (dev_req_wdata[TARGET_DISPLAY*32 +: 32]),
        .req_wstrb (dev_req_wstrb[TARGET_DISPLAY*4 +: 4]),

        .rsp_valid (dev_rsp_valid[TARGET_DISPLAY]),
        .rsp_ready (dev_rsp_ready[TARGET_DISPLAY]),
        .rsp_rdata (dev_rsp_rdata[TARGET_DISPLAY*32 +: 32]),
        .rsp_error (dev_rsp_error[TARGET_DISPLAY]),

        .top_row       (top_row),
        .cursor_row    (cursor_row),
        .cursor_col    (cursor_col),
        .cursor_enable (cursor_enable),
        .cursor_blink  (cursor_blink)
    );

    // ========================================================
    // 字模 ROM
    // ========================================================

    font_rom #(
        .INIT_FILE (FONT_INIT_FILE)
    ) u_font_rom (
        .clk       (sys_clk),
        .font_addr (font_addr),
        .font_data (font_data)
    );

    // ========================================================
    // 字符和光标渲染
    // ========================================================

    text_renderer #(
        .CLOCK_HZ (`SOC_PIXEL_CLK_HZ)
    ) u_text_renderer (
        .clk   (sys_clk),
        .reset (sys_reset),

        .h_addr (h_addr),
        .v_addr (v_addr),

        .top_row       (top_row),
        .cursor_row    (cursor_row),
        .cursor_col    (cursor_col),
        .cursor_enable (cursor_enable),
        .cursor_blink  (cursor_blink),

        .char_addr (char_addr),
        .char_data (char_data),

        .font_addr (font_addr),
        .font_data (font_data),

        .vga_data (pixel_data)
    );

    // ========================================================
    // VGA 扫描时序及物理输出
    // ========================================================

    vga_ctrl u_vga_ctrl (
        .clk        (sys_clk),
        .reset      (sys_reset),
        .pixel_data (pixel_data),

        .h_addr (h_addr),
        .v_addr (v_addr),

        .vga_r (VGA_R),
        .vga_g (VGA_G),
        .vga_b (VGA_B),

        .hsync (VGA_HS),
        .vsync (VGA_VS),

        .video_active (video_active)
    );

    // ========================================================
    // 4 号目标：键盘外设
    // ========================================================

    keyboard_device u_keyboard_device (
        .clk   (sys_clk),
        .reset (sys_reset),

        .ps2_clk  (PS2_CLK),
        .ps2_data (PS2_DATA),

        .req_valid (dev_req_valid[TARGET_KBD]),
        .req_ready (dev_req_ready[TARGET_KBD]),
        .req_addr  (dev_req_addr[TARGET_KBD*32 +: 32]),
        .req_write (dev_req_write[TARGET_KBD]),
        .req_wdata (dev_req_wdata[TARGET_KBD*32 +: 32]),
        .req_wstrb (dev_req_wstrb[TARGET_KBD*4 +: 4]),

        .rsp_valid (dev_rsp_valid[TARGET_KBD]),
        .rsp_ready (dev_rsp_ready[TARGET_KBD]),
        .rsp_rdata (dev_rsp_rdata[TARGET_KBD*32 +: 32]),
        .rsp_error (dev_rsp_error[TARGET_KBD])
    );

    // ========================================================
    // 5 号目标：GPIO 外设
    // ========================================================

    gpio_device u_gpio_device (
        .clk   (sys_clk),
        .reset (sys_reset),

        .switches (SW),
        .leds     (LED),

        .req_valid (dev_req_valid[TARGET_GPIO]),
        .req_ready (dev_req_ready[TARGET_GPIO]),
        .req_addr  (dev_req_addr[TARGET_GPIO*32 +: 32]),
        .req_write (dev_req_write[TARGET_GPIO]),
        .req_wdata (dev_req_wdata[TARGET_GPIO*32 +: 32]),
        .req_wstrb (dev_req_wstrb[TARGET_GPIO*4 +: 4]),

        .rsp_valid (dev_rsp_valid[TARGET_GPIO]),
        .rsp_ready (dev_rsp_ready[TARGET_GPIO]),
        .rsp_rdata (dev_rsp_rdata[TARGET_GPIO*32 +: 32]),
        .rsp_error (dev_rsp_error[TARGET_GPIO])
    );

    // ========================================================
    // 6 号目标：微秒定时器
    // ========================================================

    timer_device #(
        .CLOCK_HZ (`SOC_SYS_CLK_HZ)
    ) u_timer_device (
        .clk   (sys_clk),
        .reset (sys_reset),

        .req_valid (dev_req_valid[TARGET_TIMER]),
        .req_ready (dev_req_ready[TARGET_TIMER]),
        .req_addr  (dev_req_addr[TARGET_TIMER*32 +: 32]),
        .req_write (dev_req_write[TARGET_TIMER]),
        .req_wdata (dev_req_wdata[TARGET_TIMER*32 +: 32]),
        .req_wstrb (dev_req_wstrb[TARGET_TIMER*4 +: 4]),

        .rsp_valid (dev_rsp_valid[TARGET_TIMER]),
        .rsp_ready (dev_rsp_ready[TARGET_TIMER]),
        .rsp_rdata (dev_rsp_rdata[TARGET_TIMER*32 +: 32]),
        .rsp_error (dev_rsp_error[TARGET_TIMER])
    );

endmodule