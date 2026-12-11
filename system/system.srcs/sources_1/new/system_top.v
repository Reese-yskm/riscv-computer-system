`include "soc_defs.vh"

// ============================================================
// 计算机系统板级顶层
//
// 开发板：Nexys A7-100T
// FPGA：xc7a100tcsg324-1
// 工具：Vivado 2020.2
//
// 时钟：
// 板载 100 MHz 经 Clocking Wizard 生成 50 MHz。
// VGA 与其他逻辑同域，扫描计数每两拍推进，像素节奏保持 25 MHz。
// CPU、互连、存储器、外设及 VGA 均使用同一系统时钟。
//
// 复位：
// BTNC 为高电平按下的复位按钮。
// clock_reset 完成按钮同步、消抖及系统复位管理。
// 按钮不直接复位时钟 IP。
//
// 系统结构：
// CPU 取指接口直接连接 instruction_mem 的取指端口。
// CPU 数据接口与独立加载器经所有权选择后连接互连，再访问九个目标。
//
// 目标编号：
// 0：程序存储器数据端口，普通软件只读，加载器可写
// 1：数据 RAM
// 2：字符显存
// 3：显示控制寄存器
// 4：键盘
// 5：GPIO
// 6：定时器
// 7：UART 串口
// 8：像素图形控制与显存
//
// 基础地址表：
// 0x00000000～0x0000FFFF：64 KiB 指令 RAM，运行时只读。
// 0x00100000～0x0011FFFF：128 KiB 数据 RAM。
// 0x00200000～0x00201FFF：8 KiB 字符显存。
// 0x00202000～0x00203FFF：8 KiB 独立颜色属性。
// 0x00210000～0x00210FFF：显示控制寄存器。
// 0x00300000～0x00300FFF：键盘。
// 0x00400000～0x00400FFF：GPIO，+8 为未知命令提示音控制。
// 0x00500000～0x00500FFF：定时器。
// 0x00600000～0x00600FFF：UART，终端 115200、8O1；独立下载为 921600。
//
// 0x00700000～0x00700FFF：图形控制，0x00800000～0x0084AFFF：像素窗口。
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
// PROGRAM_INIT_FILE 为空时，指令 RAM 仅填充 NOP。
// 默认镜像由软件生成；也可在 SW14 加载模式下替换指令和数据。
// 按钮复位不会恢复 .mem 的上电初值，重新配置 FPGA 才重新初始化。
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
    input  wire        BTNU,      // 上方按钮：按 SW[7:0] 重载加扰密钥

    input  wire [15:0] SW,        // 板载拨码开关
    output wire [15:0] LED,       // 板载 LED

    input  wire        PS2_CLK,   // 键盘时钟输入
    input  wire        PS2_DATA,  // 键盘数据输入

    // 名称按 USB-UART 桥方向命名：TXD_IN 是 FPGA 的接收输入。
    input  wire        UART_TXD_IN,  // C4：电脑发送到 FPGA
    output wire        UART_RXD_OUT, // D4：FPGA 发送到电脑
    output wire        UART_CTS,     // D3：固定低，告知桥允许发送

    output wire [3:0]  VGA_R,     // VGA 红色分量
    output wire [3:0]  VGA_G,     // VGA 绿色分量
    output wire [3:0]  VGA_B,     // VGA 蓝色分量
    output wire        VGA_HS,    // VGA 行同步，低有效
    output wire        VGA_VS,    // VGA 场同步，低有效
    output wire        AUD_PWM,   // A11：开漏音频输出
    output wire        AUD_SD     // D12：音频输出使能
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
    localparam integer TARGET_UART    = 7;
    localparam integer TARGET_GPU     = 8;

    // ========================================================
    // 系统时钟与复位
    // ========================================================

    wire sys_clk;                 // 50 MHz 系统时钟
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
    // 独立加载器与总线所有权
    // SW14 进入加载模式，CPU 保持复位，不保存执行现场。
    // 进入/退出脉冲统一清除旧事务，RAM 内容不被复位清空。
    // q 的完整响应发完后，才交还总线并从 PC=0 重新运行。
    // ========================================================

    wire loader_active;
    reg loader_active_d;
    always @(posedge sys_clk) begin
        if(sys_reset) loader_active_d<=0;
        else loader_active_d<=loader_active;
    end
    wire loader_transition = loader_active ^ loader_active_d;
    wire bus_reset = sys_reset || loader_transition;
    wire cpu_reset = sys_reset || loader_active || loader_transition;
    wire loader_serial_out, app_serial_out;

    wire loader_req_valid, loader_req_ready, loader_req_write;
    wire [31:0] loader_req_addr, loader_req_wdata;
    wire [3:0] loader_req_wstrb;
    wire loader_rsp_valid, loader_rsp_ready, loader_rsp_error;
    wire [31:0] loader_rsp_rdata;

    uart_loader u_uart_loader (
        .clk(sys_clk),.reset(sys_reset),.select_switch(SW[14]),
        .serial_in(UART_TXD_IN),.serial_out(loader_serial_out),
        .active(loader_active),
        .req_valid(loader_req_valid),.req_ready(loader_req_ready),
        .req_addr(loader_req_addr),.req_write(loader_req_write),
        .req_wdata(loader_req_wdata),.req_wstrb(loader_req_wstrb),
        .rsp_valid(loader_rsp_valid),.rsp_ready(loader_rsp_ready),
        .rsp_rdata(loader_rsp_rdata),.rsp_error(loader_rsp_error)
    );
    assign UART_RXD_OUT = loader_active ? loader_serial_out : app_serial_out;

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
        .reset          (cpu_reset),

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
    // 八组目标接口的拼接总线
    //
    // 第 i 个目标：
    // valid、ready、write、error 使用 [i]。
    // 地址和数据使用 [i*32 +: 32]。
    // 字节写使能使用 [i*4 +: 4]。
    // ========================================================

    wire [8:0]   dev_req_valid;
    wire [8:0]   dev_req_ready;
    wire [287:0] dev_req_addr;
    wire [8:0]   dev_req_write;
    wire [287:0] dev_req_wdata;
    wire [35:0]  dev_req_wstrb;

    wire [8:0]   dev_rsp_valid;
    wire [8:0]   dev_rsp_ready;
    wire [287:0] dev_rsp_rdata;
    wire [8:0]   dev_rsp_error;

    wire bus_req_valid, bus_req_ready, bus_req_write;
    wire [31:0] bus_req_addr, bus_req_wdata;
    wire [3:0] bus_req_wstrb;
    wire bus_rsp_valid, bus_rsp_ready, bus_rsp_error;
    wire [31:0] bus_rsp_rdata;
    assign bus_req_valid=loader_active ? loader_req_valid : cpu_req_valid;
    assign bus_req_addr=loader_active ? loader_req_addr : cpu_req_addr;
    assign bus_req_write=loader_active ? loader_req_write : cpu_req_write;
    assign bus_req_wdata=loader_active ? loader_req_wdata : cpu_req_wdata;
    assign bus_req_wstrb=loader_active ? loader_req_wstrb : cpu_req_wstrb;
    assign bus_rsp_ready=loader_active ? loader_rsp_ready : cpu_rsp_ready;
    assign cpu_req_ready=!loader_active && bus_req_ready;
    assign cpu_rsp_valid=!loader_active && bus_rsp_valid;
    assign cpu_rsp_rdata=bus_rsp_rdata;
    assign cpu_rsp_error=bus_rsp_error;
    assign loader_req_ready=loader_active && bus_req_ready;
    assign loader_rsp_valid=loader_active && bus_rsp_valid;
    assign loader_rsp_rdata=bus_rsp_rdata;
    assign loader_rsp_error=bus_rsp_error;

    soc_interconnect #(
        .SLAVE_ENABLE (9'b111111111)
    ) u_soc_interconnect (
        .clk           (sys_clk),
        .reset         (bus_reset),
        .loader_write_enable(loader_active),

        .cpu_req_valid (bus_req_valid),
        .cpu_req_ready (bus_req_ready),
        .cpu_req_addr  (bus_req_addr),
        .cpu_req_write (bus_req_write),
        .cpu_req_wdata (bus_req_wdata),
        .cpu_req_wstrb (bus_req_wstrb),

        .cpu_rsp_valid (bus_rsp_valid),
        .cpu_rsp_ready (bus_rsp_ready),
        .cpu_rsp_rdata (bus_rsp_rdata),
        .cpu_rsp_error (bus_rsp_error),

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
        .reset (bus_reset),
        .loader_write_enable(loader_active),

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
        .reset (bus_reset),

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
    wire [7:0]  char_attr;        // 与 ASCII 同拍的颜色属性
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
    wire [11:0] text_pixel_data, graphics_pixel_data;
    wire graphics_enable;
    wire [11:0] pixel_data;       // renderer 输出的像素颜色
    wire        video_active;     // 对齐后的显示有效标志

    // ========================================================
    // 2 号目标：字符显存
    // CPU 端口连接互连，显示端口连接 renderer。
    // ========================================================

    text_vram u_text_vram (
        .clk   (sys_clk),
        .reset (bus_reset),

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
        .char_attr (char_attr),
        .char_data (char_data)
    );

    // ========================================================
    // 3 号目标：显示控制寄存器
    // ========================================================

    display_regs u_display_regs (
        .clk   (sys_clk),
        .reset (bus_reset),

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
        .CLOCK_HZ (`SOC_SYS_CLK_HZ)
    ) u_text_renderer (
        .clk   (sys_clk),
        .reset (bus_reset),

        .h_addr (h_addr),
        .v_addr (v_addr),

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

        .vga_data (text_pixel_data)
    );

    // ========================================================
    // VGA 扫描时序及物理输出
    // ========================================================

    // 两条渲染路径均为两拍延迟，切换只选择颜色，不改 VGA 时序。
    assign pixel_data=graphics_enable ? graphics_pixel_data : text_pixel_data;
    gpu_device u_gpu_device (
        .clk(sys_clk),.reset(cpu_reset),
        .req_valid(dev_req_valid[TARGET_GPU]),.req_ready(dev_req_ready[TARGET_GPU]),
        .req_addr(dev_req_addr[TARGET_GPU*32 +: 32]),.req_write(dev_req_write[TARGET_GPU]),
        .req_wdata(dev_req_wdata[TARGET_GPU*32 +: 32]),.req_wstrb(dev_req_wstrb[TARGET_GPU*4 +: 4]),
        .rsp_valid(dev_rsp_valid[TARGET_GPU]),.rsp_ready(dev_rsp_ready[TARGET_GPU]),
        .rsp_rdata(dev_rsp_rdata[TARGET_GPU*32 +: 32]),.rsp_error(dev_rsp_error[TARGET_GPU]),
        .h_addr(h_addr),.v_addr(v_addr),.vsync(VGA_VS),
        .graphics_enable(graphics_enable),.pixel_data(graphics_pixel_data)
    );

    vga_ctrl u_vga_ctrl (
        .clk        (sys_clk),
        .reset      (bus_reset),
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
        .reset (bus_reset),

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

    wire beep_start, beep_busy;
    audio_beep u_audio_beep (
        .clk(sys_clk),.reset(cpu_reset),.start(beep_start),
        .busy(beep_busy),.audio_pwm(AUD_PWM),.audio_sd(AUD_SD)
    );

    gpio_device u_gpio_device (
        .clk   (sys_clk),
        .reset (bus_reset),

        .beep_busy (beep_busy),
        .beep_start(beep_start),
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
        .reset (bus_reset),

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

    // ========================================================
    // 7 号目标：UART
    // 维持同一个 50 MHz 时钟域；RX 异步输入在接收器内部同步。
    // 提供收发和加扰寄存器，独立加载器在上方仲裁；不支持现场调试。
    // 本轮不实现动态 RTS/CTS 流控，电脑端应关闭硬件流控。
    // ========================================================

    assign UART_CTS = 1'b0;

    uart_device #(
        .CLOCK_HZ (`SOC_SYS_CLK_HZ),
        .BAUD (`SOC_UART_BAUD)
    ) u_uart_device (
        .clk (sys_clk),
        .reset (cpu_reset),
        .uart_rx (loader_active ? 1'b1 : UART_TXD_IN),
        .uart_tx (app_serial_out),
        .key_switches(SW[7:0]),
        .key_button(BTNU),

        .req_valid (dev_req_valid[TARGET_UART]),
        .req_ready (dev_req_ready[TARGET_UART]),
        .req_addr (dev_req_addr[TARGET_UART*32 +: 32]),
        .req_write (dev_req_write[TARGET_UART]),
        .req_wdata (dev_req_wdata[TARGET_UART*32 +: 32]),
        .req_wstrb (dev_req_wstrb[TARGET_UART*4 +: 4]),
        .rsp_valid (dev_rsp_valid[TARGET_UART]),
        .rsp_ready (dev_rsp_ready[TARGET_UART]),
        .rsp_rdata (dev_rsp_rdata[TARGET_UART*32 +: 32]),
        .rsp_error (dev_rsp_error[TARGET_UART])
    );

endmodule
