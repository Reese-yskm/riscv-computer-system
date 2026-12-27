// 硬件模块 | system_top.v | 连接处理器、存储、外设和板级引脚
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
// 原 VGA 路径与系统同域，每两拍推进，像素节奏保持 25 MHz。
// 新 DDR 显示使用独立 40 MHz，MIG 参考输入为 200 MHz。
//
// 复位：
// BTNC 为高电平按下的复位按钮。
// clock_reset 完成按钮同步、消抖及系统复位管理。
// 按钮不直接复位时钟 IP。
//
// 系统结构：
// CPU 从 BRAM 启动；DDR 取指经 I-Cache，共享 DDR 数据入口。
// CPU 与加载器经所有权选择、AXI 主机及路由访问 DDR 和原九个目标。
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
// 8：原像素图形控制与显存，以及新 DDR 显示控制寄存器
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
// 0x00700000～0x00700FFF：原图形控制，0x00800000～0x0084AFFF：原像素窗口。
// 0x00900000～0x00900FFF：DDR 显示；0x00A00000：Cache 控制。
// 0x80000000～0x86FFFFFF 可缓存；0x87000000～0x87FFFFFF 不可缓存。
//
// 显示：
// 默认 640×480，70 列×30 行字符，每格 9×16；DDR 模式为 800×600。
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
    parameter FONT_INIT_FILE    = "ascii_font.mem",
    parameter ENABLE_DDR = 1 // 板级启用 MIG；原系统行为仿真可设 0
)(
    input  wire        CLK100MHZ, // 板载 100 MHz 时钟
    input  wire        BTNC,      // 中间按钮，高电平按下
    input  wire        BTND,      // 下键：从终端重播开场，不触发全局复位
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
    output wire        AUD_SD,    // D12：音频输出使能
    input wire ACL_MISO,
    output wire ACL_SCLK, ACL_MOSI, ACL_CSN,
    output wire [12:0] DDR2_addr,
    output wire [2:0] DDR2_ba,
    output wire DDR2_cas_n,
    output wire DDR2_ck_n,
    output wire DDR2_ck_p,
    output wire DDR2_cke,
    output wire DDR2_cs_n,
    output wire [1:0] DDR2_dm,
    inout wire [15:0] DDR2_dq,
    inout wire [1:0] DDR2_dqs_n,
    inout wire [1:0] DDR2_dqs_p,
    output wire DDR2_odt,
    output wire DDR2_ras_n,
    output wire DDR2_we_n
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

    // 板载时钟只经过一组输入缓冲，再同时送入两个时钟 IP。
    // 两个 IP 的输入均设置为 No_buffer，避免重复占用 E3 引脚。
    wire board_clk_input;
    wire board_clk;
    IBUF u_board_clk_ibuf (.I(CLK100MHZ), .O(board_clk_input));
    BUFG u_board_clk_bufg (.I(board_clk_input), .O(board_clk));

    wire sys_clk;                 // 50 MHz 系统时钟
    wire sys_reset;               // 高电平有效系统复位
    wire clock_locked;            // 时钟 IP 锁定状态

    clock_reset u_clock_reset (
        .CLK100MHZ  (board_clk),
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
    wire bus_reset = sys_reset; // 切换加载模式时排空在途事务，不复位 AXI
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

    wire cpu_icache_invalidate;
    wire [31:0] perf_cycles,perf_retired,perf_mem_wait,perf_mul_wait,perf_redirects,perf_pc;
    cpu_core u_cpu_core (
        .icache_invalidate(cpu_icache_invalidate),
        .perf_cycles(perf_cycles),.perf_retired(perf_retired),.perf_mem_wait(perf_mem_wait),
        .perf_mul_wait(perf_mul_wait),.perf_redirects(perf_redirects),.perf_pc(perf_pc),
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
    reg bus_owner_loader;
    always @(posedge sys_clk) begin
        if(sys_reset) bus_owner_loader<=0;
        else if(bus_req_valid && bus_req_ready) bus_owner_loader<=loader_active;
    end
    // 切换模式后排空旧主机响应，不能误交给新主机。
    assign bus_rsp_ready=bus_owner_loader ? (!loader_active || loader_rsp_ready)
                                           : (loader_active || cpu_rsp_ready);
    assign cpu_req_ready=!loader_active && bus_req_ready;
    assign cpu_rsp_valid=!loader_active && !bus_owner_loader && bus_rsp_valid;
    assign cpu_rsp_rdata=bus_rsp_rdata;
    assign cpu_rsp_error=bus_rsp_error;
    assign loader_req_ready=loader_active && bus_req_ready;
    assign loader_rsp_valid=loader_active && bus_owner_loader && bus_rsp_valid;
    assign loader_rsp_rdata=bus_rsp_rdata;
    assign loader_rsp_error=bus_rsp_error;

    // ========================================================
    // AXI 外设主机与 DDR 路由：CPU 取指仍直连 BRAM。
    // 原有寄存器地址不变；所有数据访问先经过单拍 AXI Master。
    // ========================================================
    wire local_req_valid,local_req_ready,local_req_write;
    wire [31:0] local_req_addr,local_req_wdata;
    wire [3:0] local_req_wstrb;
    wire local_rsp_valid,local_rsp_ready,local_rsp_error;
    wire [31:0] local_rsp_rdata;
    wire pixel_clk,ddr_ref_clk,ddr_clock_locked,ddr_calibrated;
    wire pixel_reset,ddr_cpu_reset,ddr_pixel_reset;
    wire ddr_reset_request=sys_reset || !ddr_clock_locked;
    (* ASYNC_REG="TRUE" *) reg [1:0] ddr_ready_sync;
    always @(posedge sys_clk) begin
        if(sys_reset) ddr_ready_sync<=0;
        else ddr_ready_sync<={ddr_ready_sync[0],ddr_calibrated};
    end
    reset_release pixel_reset_sync(.clk(pixel_clk),.reset_request(ddr_reset_request),.reset(pixel_reset));
    reset_release cpu_axi_reset_sync(.clk(sys_clk),.reset_request(ddr_reset_request),.reset(ddr_cpu_reset));
    assign ddr_pixel_reset=pixel_reset;
    wire ddr_awid;
    wire [31:0] ddr_awaddr;
    wire [7:0] ddr_awlen;
    wire [2:0] ddr_awsize;
    wire [1:0] ddr_awburst;
    wire ddr_awlock;
    wire [3:0] ddr_awcache;
    wire [2:0] ddr_awprot;
    wire [3:0] ddr_awqos;
    wire ddr_awvalid;
    wire ddr_awready;
    wire [63:0] ddr_wdata;
    wire [7:0] ddr_wstrb;
    wire ddr_wlast;
    wire ddr_wvalid;
    wire ddr_wready;
    wire ddr_bid;
    assign ddr_bid=0;
    wire [1:0] ddr_bresp;
    wire ddr_bvalid;
    wire ddr_bready;
    wire ddr_arid;
    wire [31:0] ddr_araddr;
    wire [7:0] ddr_arlen;
    wire [2:0] ddr_arsize;
    wire [1:0] ddr_arburst;
    wire ddr_arlock;
    wire [3:0] ddr_arcache;
    wire [2:0] ddr_arprot;
    wire [3:0] ddr_arqos;
    wire ddr_arvalid;
    wire ddr_arready;
    wire ddr_rid;
    assign ddr_rid=0;
    wire [63:0] ddr_rdata;
    wire [1:0] ddr_rresp;
    wire ddr_rlast;
    wire ddr_rvalid;
    wire ddr_rready;
    wire scan_awid;
    wire [31:0] scan_awaddr;
    wire [7:0] scan_awlen;
    wire [2:0] scan_awsize;
    wire [1:0] scan_awburst;
    wire scan_awlock;
    wire [3:0] scan_awcache;
    wire [2:0] scan_awprot;
    wire [3:0] scan_awqos;
    wire scan_awvalid;
    wire scan_awready;
    wire [63:0] scan_wdata;
    wire [7:0] scan_wstrb;
    wire scan_wlast;
    wire scan_wvalid;
    wire scan_wready;
    wire scan_bid;
    assign scan_bid=0;
    wire [1:0] scan_bresp;
    wire scan_bvalid;
    wire scan_bready;
    wire scan_arid;
    wire [31:0] scan_araddr;
    wire [7:0] scan_arlen;
    wire [2:0] scan_arsize;
    wire [1:0] scan_arburst;
    wire scan_arlock;
    wire [3:0] scan_arcache;
    wire [2:0] scan_arprot;
    wire [3:0] scan_arqos;
    wire scan_arvalid;
    wire scan_arready;
    wire scan_rid;
    assign scan_rid=0;
    wire [63:0] scan_rdata;
    wire [1:0] scan_rresp;
    wire scan_rlast;
    wire scan_rvalid;
    wire scan_rready;
    // ========================================================
    // DDR Cache：低 112 MiB 可缓存，高 16 MiB 保留给显存/共享缓冲。
    // 两个 4 KiB Cache 共 8 KiB 数据；读 miss 使用四拍 AXI64。
    // ========================================================
    wire uncached_req_valid,uncached_req_ready,uncached_req_write,uncached_rsp_valid,uncached_rsp_ready,uncached_rsp_error;
    wire [31:0] uncached_req_addr,uncached_req_wdata,uncached_rsp_rdata;
    wire [3:0] uncached_req_wstrb;
    wire dc_req_valid,dc_req_ready,dc_req_write,dc_rsp_valid,dc_rsp_ready,dc_rsp_error;
    wire [31:0] dc_req_addr,dc_req_wdata,dc_rsp_rdata;
    wire [3:0] dc_req_wstrb;

    wire d_cache_enabled,i_cache_enabled,d_invalidate,i_invalidate,d_busy,i_busy;
    wire [31:0] d_hits,d_misses,i_hits,i_misses;
    wire raw_awid;
    wire [31:0] raw_awaddr;
    wire [7:0] raw_awlen;
    wire [2:0] raw_awsize;
    wire [1:0] raw_awburst;
    wire raw_awlock;
    wire [3:0] raw_awcache;
    wire [2:0] raw_awprot;
    wire [3:0] raw_awqos;
    wire raw_awvalid;
    wire raw_awready;
    wire [63:0] raw_wdata;
    wire [7:0] raw_wstrb;
    wire raw_wlast;
    wire raw_wvalid;
    wire raw_wready;
    wire raw_bid;
    wire [1:0] raw_bresp;
    wire raw_bvalid;
    wire raw_bready;
    wire raw_arid;
    wire [31:0] raw_araddr;
    wire [7:0] raw_arlen;
    wire [2:0] raw_arsize;
    wire [1:0] raw_arburst;
    wire raw_arlock;
    wire [3:0] raw_arcache;
    wire [2:0] raw_arprot;
    wire [3:0] raw_arqos;
    wire raw_arvalid;
    wire raw_arready;
    wire raw_rid;
    wire [63:0] raw_rdata;
    wire [1:0] raw_rresp;
    wire raw_rlast;
    wire raw_rvalid;
    wire raw_rready;
    wire dc_axi_awid;
    wire [31:0] dc_axi_awaddr;
    wire [7:0] dc_axi_awlen;
    wire [2:0] dc_axi_awsize;
    wire [1:0] dc_axi_awburst;
    wire dc_axi_awlock;
    wire [3:0] dc_axi_awcache;
    wire [2:0] dc_axi_awprot;
    wire [3:0] dc_axi_awqos;
    wire dc_axi_awvalid;
    wire dc_axi_awready;
    wire [63:0] dc_axi_wdata;
    wire [7:0] dc_axi_wstrb;
    wire dc_axi_wlast;
    wire dc_axi_wvalid;
    wire dc_axi_wready;
    wire dc_axi_bid;
    wire [1:0] dc_axi_bresp;
    wire dc_axi_bvalid;
    wire dc_axi_bready;
    wire dc_axi_arid;
    wire [31:0] dc_axi_araddr;
    wire [7:0] dc_axi_arlen;
    wire [2:0] dc_axi_arsize;
    wire [1:0] dc_axi_arburst;
    wire dc_axi_arlock;
    wire [3:0] dc_axi_arcache;
    wire [2:0] dc_axi_arprot;
    wire [3:0] dc_axi_arqos;
    wire dc_axi_arvalid;
    wire dc_axi_arready;
    wire dc_axi_rid;
    wire [63:0] dc_axi_rdata;
    wire [1:0] dc_axi_rresp;
    wire dc_axi_rlast;
    wire dc_axi_rvalid;
    wire dc_axi_rready;
    wire ic_axi_awid;
    wire [31:0] ic_axi_awaddr;
    wire [7:0] ic_axi_awlen;
    wire [2:0] ic_axi_awsize;
    wire [1:0] ic_axi_awburst;
    wire ic_axi_awlock;
    wire [3:0] ic_axi_awcache;
    wire [2:0] ic_axi_awprot;
    wire [3:0] ic_axi_awqos;
    wire ic_axi_awvalid;
    wire ic_axi_awready;
    wire [63:0] ic_axi_wdata;
    wire [7:0] ic_axi_wstrb;
    wire ic_axi_wlast;
    wire ic_axi_wvalid;
    wire ic_axi_wready;
    wire ic_axi_bid;
    wire [1:0] ic_axi_bresp;
    wire ic_axi_bvalid;
    wire ic_axi_bready;
    wire ic_axi_arid;
    wire [31:0] ic_axi_araddr;
    wire [7:0] ic_axi_arlen;
    wire [2:0] ic_axi_arsize;
    wire [1:0] ic_axi_arburst;
    wire ic_axi_arlock;
    wire [3:0] ic_axi_arcache;
    wire [2:0] ic_axi_arprot;
    wire [3:0] ic_axi_arqos;
    wire ic_axi_arvalid;
    wire ic_axi_arready;
    wire ic_axi_rid;
    wire [63:0] ic_axi_rdata;
    wire [1:0] ic_axi_rresp;
    wire ic_axi_rlast;
    wire ic_axi_rvalid;
    wire ic_axi_rready;
    cached_data_port u_cached_data_port(.clk(sys_clk),.reset(sys_reset),.ddr_ready(ddr_ready_sync[1]),
.req_valid(bus_req_valid),
.req_ready(bus_req_ready),
.req_addr(bus_req_addr),
.req_write(bus_req_write),
.req_wdata(bus_req_wdata),
.req_wstrb(bus_req_wstrb),
.rsp_valid(bus_rsp_valid),
.rsp_ready(bus_rsp_ready),
.rsp_rdata(bus_rsp_rdata),
.rsp_error(bus_rsp_error),
.cache_req_valid(dc_req_valid),
.cache_req_ready(dc_req_ready),
.cache_req_addr(dc_req_addr),
.cache_req_write(dc_req_write),
.cache_req_wdata(dc_req_wdata),
.cache_req_wstrb(dc_req_wstrb),
.cache_rsp_valid(dc_rsp_valid),
.cache_rsp_ready(dc_rsp_ready),
.cache_rsp_rdata(dc_rsp_rdata),
.cache_rsp_error(dc_rsp_error),
.bypass_req_valid(uncached_req_valid),
.bypass_req_ready(uncached_req_ready),
.bypass_req_addr(uncached_req_addr),
.bypass_req_write(uncached_req_write),
.bypass_req_wdata(uncached_req_wdata),
.bypass_req_wstrb(uncached_req_wstrb),
.bypass_rsp_valid(uncached_rsp_valid),
.bypass_rsp_ready(uncached_rsp_ready),
.bypass_rsp_rdata(uncached_rsp_rdata),
.bypass_rsp_error(uncached_rsp_error),
        .d_enabled(d_cache_enabled),.i_enabled(i_cache_enabled),.d_invalidate(d_invalidate),.i_invalidate(i_invalidate),
        .d_busy(d_busy),.i_busy(i_busy),.d_hits(d_hits),.d_misses(d_misses),.i_hits(i_hits),.i_misses(i_misses));
    ddr_cache u_dcache(.clk(sys_clk),.reset(sys_reset),.invalidate(d_invalidate || loader_transition || !ddr_ready_sync[1]),
        .enabled(d_cache_enabled),.hit_count(d_hits),.miss_count(d_misses),.busy(d_busy),
.req_valid(dc_req_valid),
.req_ready(dc_req_ready),
.req_addr(dc_req_addr),
.req_write(dc_req_write),
.req_wdata(dc_req_wdata),
.req_wstrb(dc_req_wstrb),
.rsp_valid(dc_rsp_valid),
.rsp_ready(dc_rsp_ready),
.rsp_rdata(dc_rsp_rdata),
.rsp_error(dc_rsp_error),
        .m_awid(dc_axi_awid),
        .m_awaddr(dc_axi_awaddr),
        .m_awlen(dc_axi_awlen),
        .m_awsize(dc_axi_awsize),
        .m_awburst(dc_axi_awburst),
        .m_awlock(dc_axi_awlock),
        .m_awcache(dc_axi_awcache),
        .m_awprot(dc_axi_awprot),
        .m_awqos(dc_axi_awqos),
        .m_awvalid(dc_axi_awvalid),
        .m_awready(dc_axi_awready),
        .m_wdata(dc_axi_wdata),
        .m_wstrb(dc_axi_wstrb),
        .m_wlast(dc_axi_wlast),
        .m_wvalid(dc_axi_wvalid),
        .m_wready(dc_axi_wready),
        .m_bid(dc_axi_bid),
        .m_bresp(dc_axi_bresp),
        .m_bvalid(dc_axi_bvalid),
        .m_bready(dc_axi_bready),
        .m_arid(dc_axi_arid),
        .m_araddr(dc_axi_araddr),
        .m_arlen(dc_axi_arlen),
        .m_arsize(dc_axi_arsize),
        .m_arburst(dc_axi_arburst),
        .m_arlock(dc_axi_arlock),
        .m_arcache(dc_axi_arcache),
        .m_arprot(dc_axi_arprot),
        .m_arqos(dc_axi_arqos),
        .m_arvalid(dc_axi_arvalid),
        .m_arready(dc_axi_arready),
        .m_rid(dc_axi_rid),
        .m_rdata(dc_axi_rdata),
        .m_rresp(dc_axi_rresp),
        .m_rlast(dc_axi_rlast),
        .m_rvalid(dc_axi_rvalid),
        .m_rready(dc_axi_rready));
    wire bram_if_req_valid,bram_if_req_ready,bram_if_rsp_valid,bram_if_rsp_ready,bram_if_rsp_error;
    wire [31:0] bram_if_req_addr,bram_if_rsp_rdata;
    wire ic_req_valid,ic_req_ready,ic_rsp_valid,ic_rsp_ready,ic_rsp_error;
    wire [31:0] ic_req_addr,ic_rsp_rdata;
    cached_fetch_port u_cached_fetch_port(.clk(sys_clk),.reset(sys_reset),.cancel(cpu_reset),
        .ddr_ready(ddr_ready_sync[1]),.req_valid(if_req_valid),.req_ready(if_req_ready),.req_addr(if_req_addr),
        .rsp_valid(if_rsp_valid),.rsp_ready(if_rsp_ready),.rsp_rdata(if_rsp_rdata),.rsp_error(if_rsp_error),
        .bram_req_valid(bram_if_req_valid),.bram_req_ready(bram_if_req_ready),.bram_req_addr(bram_if_req_addr),
        .bram_rsp_valid(bram_if_rsp_valid),.bram_rsp_ready(bram_if_rsp_ready),.bram_rsp_rdata(bram_if_rsp_rdata),.bram_rsp_error(bram_if_rsp_error),
        .cache_req_valid(ic_req_valid),.cache_req_ready(ic_req_ready),.cache_req_addr(ic_req_addr),
        .cache_rsp_valid(ic_rsp_valid),.cache_rsp_ready(ic_rsp_ready),.cache_rsp_rdata(ic_rsp_rdata),.cache_rsp_error(ic_rsp_error));
    ddr_cache #(.READ_ONLY(1)) u_icache(.clk(sys_clk),.reset(sys_reset),
        .invalidate(i_invalidate || loader_transition || cpu_icache_invalidate || !ddr_ready_sync[1]),.enabled(i_cache_enabled),
        .hit_count(i_hits),.miss_count(i_misses),.busy(i_busy),
        .req_valid(ic_req_valid),.req_ready(ic_req_ready),.req_addr(ic_req_addr),
        .req_write(1'b0),.req_wdata(32'b0),.req_wstrb(4'b0),
        .rsp_valid(ic_rsp_valid),.rsp_ready(ic_rsp_ready),.rsp_rdata(ic_rsp_rdata),.rsp_error(ic_rsp_error),
        .m_awid(ic_axi_awid),
        .m_awaddr(ic_axi_awaddr),
        .m_awlen(ic_axi_awlen),
        .m_awsize(ic_axi_awsize),
        .m_awburst(ic_axi_awburst),
        .m_awlock(ic_axi_awlock),
        .m_awcache(ic_axi_awcache),
        .m_awprot(ic_axi_awprot),
        .m_awqos(ic_axi_awqos),
        .m_awvalid(ic_axi_awvalid),
        .m_awready(ic_axi_awready),
        .m_wdata(ic_axi_wdata),
        .m_wstrb(ic_axi_wstrb),
        .m_wlast(ic_axi_wlast),
        .m_wvalid(ic_axi_wvalid),
        .m_wready(ic_axi_wready),
        .m_bid(ic_axi_bid),
        .m_bresp(ic_axi_bresp),
        .m_bvalid(ic_axi_bvalid),
        .m_bready(ic_axi_bready),
        .m_arid(ic_axi_arid),
        .m_araddr(ic_axi_araddr),
        .m_arlen(ic_axi_arlen),
        .m_arsize(ic_axi_arsize),
        .m_arburst(ic_axi_arburst),
        .m_arlock(ic_axi_arlock),
        .m_arcache(ic_axi_arcache),
        .m_arprot(ic_axi_arprot),
        .m_arqos(ic_axi_arqos),
        .m_arvalid(ic_axi_arvalid),
        .m_arready(ic_axi_arready),
        .m_rid(ic_axi_rid),
        .m_rdata(ic_axi_rdata),
        .m_rresp(ic_axi_rresp),
        .m_rlast(ic_axi_rlast),
        .m_rvalid(ic_axi_rvalid),
        .m_rready(ic_axi_rready));
    cache_axi_arbiter u_cache_axi_arbiter(.clk(sys_clk),.reset(sys_reset),
        .s0_awid(raw_awid),
        .s0_awaddr(raw_awaddr),
        .s0_awlen(raw_awlen),
        .s0_awsize(raw_awsize),
        .s0_awburst(raw_awburst),
        .s0_awlock(raw_awlock),
        .s0_awcache(raw_awcache),
        .s0_awprot(raw_awprot),
        .s0_awqos(raw_awqos),
        .s0_awvalid(raw_awvalid),
        .s0_awready(raw_awready),
        .s0_wdata(raw_wdata),
        .s0_wstrb(raw_wstrb),
        .s0_wlast(raw_wlast),
        .s0_wvalid(raw_wvalid),
        .s0_wready(raw_wready),
        .s0_bid(raw_bid),
        .s0_bresp(raw_bresp),
        .s0_bvalid(raw_bvalid),
        .s0_bready(raw_bready),
        .s0_arid(raw_arid),
        .s0_araddr(raw_araddr),
        .s0_arlen(raw_arlen),
        .s0_arsize(raw_arsize),
        .s0_arburst(raw_arburst),
        .s0_arlock(raw_arlock),
        .s0_arcache(raw_arcache),
        .s0_arprot(raw_arprot),
        .s0_arqos(raw_arqos),
        .s0_arvalid(raw_arvalid),
        .s0_arready(raw_arready),
        .s0_rid(raw_rid),
        .s0_rdata(raw_rdata),
        .s0_rresp(raw_rresp),
        .s0_rlast(raw_rlast),
        .s0_rvalid(raw_rvalid),
        .s0_rready(raw_rready),
        .s1_awid(dc_axi_awid),
        .s1_awaddr(dc_axi_awaddr),
        .s1_awlen(dc_axi_awlen),
        .s1_awsize(dc_axi_awsize),
        .s1_awburst(dc_axi_awburst),
        .s1_awlock(dc_axi_awlock),
        .s1_awcache(dc_axi_awcache),
        .s1_awprot(dc_axi_awprot),
        .s1_awqos(dc_axi_awqos),
        .s1_awvalid(dc_axi_awvalid),
        .s1_awready(dc_axi_awready),
        .s1_wdata(dc_axi_wdata),
        .s1_wstrb(dc_axi_wstrb),
        .s1_wlast(dc_axi_wlast),
        .s1_wvalid(dc_axi_wvalid),
        .s1_wready(dc_axi_wready),
        .s1_bid(dc_axi_bid),
        .s1_bresp(dc_axi_bresp),
        .s1_bvalid(dc_axi_bvalid),
        .s1_bready(dc_axi_bready),
        .s1_arid(dc_axi_arid),
        .s1_araddr(dc_axi_araddr),
        .s1_arlen(dc_axi_arlen),
        .s1_arsize(dc_axi_arsize),
        .s1_arburst(dc_axi_arburst),
        .s1_arlock(dc_axi_arlock),
        .s1_arcache(dc_axi_arcache),
        .s1_arprot(dc_axi_arprot),
        .s1_arqos(dc_axi_arqos),
        .s1_arvalid(dc_axi_arvalid),
        .s1_arready(dc_axi_arready),
        .s1_rid(dc_axi_rid),
        .s1_rdata(dc_axi_rdata),
        .s1_rresp(dc_axi_rresp),
        .s1_rlast(dc_axi_rlast),
        .s1_rvalid(dc_axi_rvalid),
        .s1_rready(dc_axi_rready),
        .s2_awid(ic_axi_awid),
        .s2_awaddr(ic_axi_awaddr),
        .s2_awlen(ic_axi_awlen),
        .s2_awsize(ic_axi_awsize),
        .s2_awburst(ic_axi_awburst),
        .s2_awlock(ic_axi_awlock),
        .s2_awcache(ic_axi_awcache),
        .s2_awprot(ic_axi_awprot),
        .s2_awqos(ic_axi_awqos),
        .s2_awvalid(ic_axi_awvalid),
        .s2_awready(ic_axi_awready),
        .s2_wdata(ic_axi_wdata),
        .s2_wstrb(ic_axi_wstrb),
        .s2_wlast(ic_axi_wlast),
        .s2_wvalid(ic_axi_wvalid),
        .s2_wready(ic_axi_wready),
        .s2_bid(ic_axi_bid),
        .s2_bresp(ic_axi_bresp),
        .s2_bvalid(ic_axi_bvalid),
        .s2_bready(ic_axi_bready),
        .s2_arid(ic_axi_arid),
        .s2_araddr(ic_axi_araddr),
        .s2_arlen(ic_axi_arlen),
        .s2_arsize(ic_axi_arsize),
        .s2_arburst(ic_axi_arburst),
        .s2_arlock(ic_axi_arlock),
        .s2_arcache(ic_axi_arcache),
        .s2_arprot(ic_axi_arprot),
        .s2_arqos(ic_axi_arqos),
        .s2_arvalid(ic_axi_arvalid),
        .s2_arready(ic_axi_arready),
        .s2_rid(ic_axi_rid),
        .s2_rdata(ic_axi_rdata),
        .s2_rresp(ic_axi_rresp),
        .s2_rlast(ic_axi_rlast),
        .s2_rvalid(ic_axi_rvalid),
        .s2_rready(ic_axi_rready),
        .m_awid(ddr_awid),
        .m_awaddr(ddr_awaddr),
        .m_awlen(ddr_awlen),
        .m_awsize(ddr_awsize),
        .m_awburst(ddr_awburst),
        .m_awlock(ddr_awlock),
        .m_awcache(ddr_awcache),
        .m_awprot(ddr_awprot),
        .m_awqos(ddr_awqos),
        .m_awvalid(ddr_awvalid),
        .m_awready(ddr_awready),
        .m_wdata(ddr_wdata),
        .m_wstrb(ddr_wstrb),
        .m_wlast(ddr_wlast),
        .m_wvalid(ddr_wvalid),
        .m_wready(ddr_wready),
        .m_bid(ddr_bid),
        .m_bresp(ddr_bresp),
        .m_bvalid(ddr_bvalid),
        .m_bready(ddr_bready),
        .m_arid(ddr_arid),
        .m_araddr(ddr_araddr),
        .m_arlen(ddr_arlen),
        .m_arsize(ddr_arsize),
        .m_arburst(ddr_arburst),
        .m_arlock(ddr_arlock),
        .m_arcache(ddr_arcache),
        .m_arprot(ddr_arprot),
        .m_arqos(ddr_arqos),
        .m_arvalid(ddr_arvalid),
        .m_arready(ddr_arready),
        .m_rid(ddr_rid),
        .m_rdata(ddr_rdata),
        .m_rresp(ddr_rresp),
        .m_rlast(ddr_rlast),
        .m_rvalid(ddr_rvalid),
        .m_rready(ddr_rready));
    soc_axi_bridge u_soc_axi_bridge(.clk(sys_clk),.reset(bus_reset),.ddr_ready(ddr_ready_sync[1]),
        .req_valid(uncached_req_valid),.req_ready(uncached_req_ready),.req_addr(uncached_req_addr),
        .req_write(uncached_req_write),.req_wdata(uncached_req_wdata),.req_wstrb(uncached_req_wstrb),
        .rsp_valid(uncached_rsp_valid),.rsp_ready(uncached_rsp_ready),.rsp_rdata(uncached_rsp_rdata),.rsp_error(uncached_rsp_error),
        .local_req_valid(local_req_valid),.local_req_ready(local_req_ready),.local_req_addr(local_req_addr),
        .local_req_write(local_req_write),.local_req_wdata(local_req_wdata),.local_req_wstrb(local_req_wstrb),
        .local_rsp_valid(local_rsp_valid),.local_rsp_ready(local_rsp_ready),
        .local_rsp_rdata(local_rsp_rdata),.local_rsp_error(local_rsp_error),
        .ddr_awid(raw_awid),
        .ddr_awaddr(raw_awaddr),
        .ddr_awlen(raw_awlen),
        .ddr_awsize(raw_awsize),
        .ddr_awburst(raw_awburst),
        .ddr_awlock(raw_awlock),
        .ddr_awcache(raw_awcache),
        .ddr_awprot(raw_awprot),
        .ddr_awqos(raw_awqos),
        .ddr_awvalid(raw_awvalid),
        .ddr_awready(raw_awready),
        .ddr_wdata(raw_wdata),
        .ddr_wstrb(raw_wstrb),
        .ddr_wlast(raw_wlast),
        .ddr_wvalid(raw_wvalid),
        .ddr_wready(raw_wready),
        .ddr_bid(raw_bid),
        .ddr_bresp(raw_bresp),
        .ddr_bvalid(raw_bvalid),
        .ddr_bready(raw_bready),
        .ddr_arid(raw_arid),
        .ddr_araddr(raw_araddr),
        .ddr_arlen(raw_arlen),
        .ddr_arsize(raw_arsize),
        .ddr_arburst(raw_arburst),
        .ddr_arlock(raw_arlock),
        .ddr_arcache(raw_arcache),
        .ddr_arprot(raw_arprot),
        .ddr_arqos(raw_arqos),
        .ddr_arvalid(raw_arvalid),
        .ddr_arready(raw_arready),
        .ddr_rid(raw_rid),
        .ddr_rdata(raw_rdata),
        .ddr_rresp(raw_rresp),
        .ddr_rlast(raw_rlast),
        .ddr_rvalid(raw_rvalid),
        .ddr_rready(raw_rready));
    wire film_start,film_busy,film_fault,allow_fill;
    wire [31:0] gpu_req_wdata;
    generate if(ENABLE_DDR) begin: g_ddr
        clk_wiz_ddr clocks(.clk_in1(board_clk),.clk_out1(ddr_ref_clk),
                           .clk_out2(pixel_clk),.locked(ddr_clock_locked));
        // CPU、开场 DMA 和 JTAG 共用原 CPU 端口，VGA 扫描口不变。
        // 读写独立仲裁。从地址请求开始锁定，直到最后一拍或写响应握手。
        localparam NONE=2'd0, CPU=2'd1, DMA=2'd2, JTAG=2'd3;
        reg [1:0] reader,writer;
        wire bus_awid, jt_awid, film_awid;
        wire [31:0] bus_awaddr, jt_awaddr, film_awaddr;
        wire [7:0] bus_awlen, jt_awlen, film_awlen;
        wire [2:0] bus_awsize, jt_awsize, film_awsize;
        wire [1:0] bus_awburst, jt_awburst, film_awburst;
        wire bus_awlock, jt_awlock, film_awlock;
        wire [3:0] bus_awcache, jt_awcache, film_awcache;
        wire [2:0] bus_awprot, jt_awprot, film_awprot;
        wire [3:0] bus_awqos, jt_awqos, film_awqos;
        wire bus_awvalid, jt_awvalid, film_awvalid;
        wire bus_awready, jt_awready, film_awready;
        wire [63:0] bus_wdata, jt_wdata, film_wdata;
        wire [7:0] bus_wstrb, jt_wstrb, film_wstrb;
        wire bus_wlast, jt_wlast, film_wlast;
        wire bus_wvalid, jt_wvalid, film_wvalid;
        wire bus_wready, jt_wready, film_wready;
        wire [1:0] bus_bresp, jt_bresp, film_bresp;
        wire bus_bvalid, jt_bvalid, film_bvalid;
        wire bus_bready, jt_bready, film_bready;
        wire bus_arid, jt_arid, film_arid;
        wire [31:0] bus_araddr, jt_araddr, film_araddr;
        wire [7:0] bus_arlen, jt_arlen, film_arlen;
        wire [2:0] bus_arsize, jt_arsize, film_arsize;
        wire [1:0] bus_arburst, jt_arburst, film_arburst;
        wire bus_arlock, jt_arlock, film_arlock;
        wire [3:0] bus_arcache, jt_arcache, film_arcache;
        wire [2:0] bus_arprot, jt_arprot, film_arprot;
        wire [3:0] bus_arqos, jt_arqos, film_arqos;
        wire bus_arvalid, jt_arvalid, film_arvalid;
        wire bus_arready, jt_arready, film_arready;
        wire [63:0] bus_rdata, jt_rdata, film_rdata;
        wire [1:0] bus_rresp, jt_rresp, film_rresp;
        wire bus_rlast, jt_rlast, film_rlast;
        wire bus_rvalid, jt_rvalid, film_rvalid;
        wire bus_rready, jt_rready, film_rready;

        always @(posedge sys_clk) begin
            if(ddr_cpu_reset) begin reader<=NONE;writer<=NONE;end
            else begin
                if(reader==NONE) begin
                    if(ddr_arvalid) reader<=CPU;
                    else if(film_arvalid) reader<=DMA;
                    else if(jt_arvalid && ddr_ready_sync[1]) reader<=JTAG;
                end else if(bus_rvalid && bus_rlast && bus_rready) reader<=NONE;
                if(writer==NONE) begin
                    if(ddr_awvalid) writer<=CPU;
                    else if(film_awvalid) writer<=DMA;
                    else if(jt_awvalid && ddr_ready_sync[1]) writer<=JTAG;
                end else if(bus_bvalid && bus_bready) writer<=NONE;
            end
        end

        boot_jtag loader(.aclk(sys_clk),.aresetn(!ddr_cpu_reset),
            .m_axi_awid(jt_awid),
            .m_axi_awaddr(jt_awaddr),
            .m_axi_awlen(jt_awlen),
            .m_axi_awsize(jt_awsize),
            .m_axi_awburst(jt_awburst),
            .m_axi_awlock(jt_awlock),
            .m_axi_awcache(jt_awcache),
            .m_axi_awprot(jt_awprot),
            .m_axi_awqos(jt_awqos),
            .m_axi_awvalid(jt_awvalid),
            .m_axi_awready(jt_awready),
            .m_axi_wdata(jt_wdata),
            .m_axi_wstrb(jt_wstrb),
            .m_axi_wlast(jt_wlast),
            .m_axi_wvalid(jt_wvalid),
            .m_axi_wready(jt_wready),
            .m_axi_bresp(jt_bresp),
            .m_axi_bvalid(jt_bvalid),
            .m_axi_bready(jt_bready),
            .m_axi_arid(jt_arid),
            .m_axi_araddr(jt_araddr),
            .m_axi_arlen(jt_arlen),
            .m_axi_arsize(jt_arsize),
            .m_axi_arburst(jt_arburst),
            .m_axi_arlock(jt_arlock),
            .m_axi_arcache(jt_arcache),
            .m_axi_arprot(jt_arprot),
            .m_axi_arqos(jt_arqos),
            .m_axi_arvalid(jt_arvalid),
            .m_axi_arready(jt_arready),
            .m_axi_rdata(jt_rdata),
            .m_axi_rresp(jt_rresp),
            .m_axi_rlast(jt_rlast),
            .m_axi_rvalid(jt_rvalid),
            .m_axi_rready(jt_rready),
            .m_axi_bid(1'b0),.m_axi_rid(1'b0));

        boot_player player(.clk(sys_clk),.reset(ddr_cpu_reset),
            .start(film_start),.command(gpu_req_wdata),.busy(film_busy),.fault(film_fault),
            .allow_fill(allow_fill),
            .araddr(film_araddr),
            .arvalid(film_arvalid),
            .arready(film_arready),
            .rdata(film_rdata),
            .rvalid(film_rvalid),
            .rlast(film_rlast),
            .rresp(film_rresp),
            .rready(film_rready),
            .awaddr(film_awaddr),
            .awlen(film_awlen),
            .awvalid(film_awvalid),
            .awready(film_awready),
            .wdata(film_wdata),
            .wvalid(film_wvalid),
            .wlast(film_wlast),
            .wready(film_wready),
            .bvalid(film_bvalid),
            .bresp(film_bresp),
            .bready(film_bready));
        assign film_awid=0;
        assign bus_awid=(writer==CPU?ddr_awid:(writer==DMA?film_awid:jt_awid));
        assign bus_awaddr=(writer==CPU?ddr_awaddr:(writer==DMA?film_awaddr:jt_awaddr));
        assign bus_awlen=(writer==CPU?ddr_awlen:(writer==DMA?film_awlen:jt_awlen));
        assign film_awsize=3;
        assign bus_awsize=(writer==CPU?ddr_awsize:(writer==DMA?film_awsize:jt_awsize));
        assign film_awburst=1;
        assign bus_awburst=(writer==CPU?ddr_awburst:(writer==DMA?film_awburst:jt_awburst));
        assign film_awlock=0;
        assign bus_awlock=(writer==CPU?ddr_awlock:(writer==DMA?film_awlock:jt_awlock));
        assign film_awcache=0;
        assign bus_awcache=(writer==CPU?ddr_awcache:(writer==DMA?film_awcache:jt_awcache));
        assign film_awprot=0;
        assign bus_awprot=(writer==CPU?ddr_awprot:(writer==DMA?film_awprot:jt_awprot));
        assign film_awqos=0;
        assign bus_awqos=(writer==CPU?ddr_awqos:(writer==DMA?film_awqos:jt_awqos));
        assign bus_awvalid=writer!=NONE && (writer==CPU?ddr_awvalid:(writer==DMA?film_awvalid:jt_awvalid));
        assign ddr_awready=writer==CPU && bus_awready;
        assign film_awready=writer==DMA && bus_awready;
        assign jt_awready=writer==JTAG && bus_awready;
        assign bus_wdata=(writer==CPU?ddr_wdata:(writer==DMA?film_wdata:jt_wdata));
        assign film_wstrb=255;
        assign bus_wstrb=(writer==CPU?ddr_wstrb:(writer==DMA?film_wstrb:jt_wstrb));
        assign bus_wlast=(writer==CPU?ddr_wlast:(writer==DMA?film_wlast:jt_wlast));
        assign bus_wvalid=writer!=NONE && (writer==CPU?ddr_wvalid:(writer==DMA?film_wvalid:jt_wvalid));
        assign ddr_wready=writer==CPU && bus_wready;
        assign film_wready=writer==DMA && bus_wready;
        assign jt_wready=writer==JTAG && bus_wready;
        assign ddr_bresp=bus_bresp;
        assign film_bresp=bus_bresp;
        assign jt_bresp=bus_bresp;
        assign ddr_bvalid=writer==CPU && bus_bvalid;
        assign film_bvalid=writer==DMA && bus_bvalid;
        assign jt_bvalid=writer==JTAG && bus_bvalid;
        assign bus_bready=writer!=NONE && (writer==CPU?ddr_bready:(writer==DMA?film_bready:jt_bready));
        assign film_arid=0;
        assign bus_arid=(reader==CPU?ddr_arid:(reader==DMA?film_arid:jt_arid));
        assign bus_araddr=(reader==CPU?ddr_araddr:(reader==DMA?film_araddr:jt_araddr));
        assign film_arlen=63;
        assign bus_arlen=(reader==CPU?ddr_arlen:(reader==DMA?film_arlen:jt_arlen));
        assign film_arsize=3;
        assign bus_arsize=(reader==CPU?ddr_arsize:(reader==DMA?film_arsize:jt_arsize));
        assign film_arburst=1;
        assign bus_arburst=(reader==CPU?ddr_arburst:(reader==DMA?film_arburst:jt_arburst));
        assign film_arlock=0;
        assign bus_arlock=(reader==CPU?ddr_arlock:(reader==DMA?film_arlock:jt_arlock));
        assign film_arcache=0;
        assign bus_arcache=(reader==CPU?ddr_arcache:(reader==DMA?film_arcache:jt_arcache));
        assign film_arprot=0;
        assign bus_arprot=(reader==CPU?ddr_arprot:(reader==DMA?film_arprot:jt_arprot));
        assign film_arqos=0;
        assign bus_arqos=(reader==CPU?ddr_arqos:(reader==DMA?film_arqos:jt_arqos));
        assign bus_arvalid=reader!=NONE && (reader==CPU?ddr_arvalid:(reader==DMA?film_arvalid:jt_arvalid));
        assign ddr_arready=reader==CPU && bus_arready;
        assign film_arready=reader==DMA && bus_arready;
        assign jt_arready=reader==JTAG && bus_arready;
        assign ddr_rdata=bus_rdata;
        assign film_rdata=bus_rdata;
        assign jt_rdata=bus_rdata;
        assign ddr_rresp=bus_rresp;
        assign film_rresp=bus_rresp;
        assign jt_rresp=bus_rresp;
        assign ddr_rlast=reader==CPU && bus_rlast;
        assign film_rlast=reader==DMA && bus_rlast;
        assign jt_rlast=reader==JTAG && bus_rlast;
        assign ddr_rvalid=reader==CPU && bus_rvalid;
        assign film_rvalid=reader==DMA && bus_rvalid;
        assign jt_rvalid=reader==JTAG && bus_rvalid;
        assign bus_rready=reader!=NONE && (reader==CPU?ddr_rready:(reader==DMA?film_rready:jt_rready));
        ddr_fabric_wrapper fabric(.cpu_clk(sys_clk),.scan_clk(pixel_clk),.ref_clk(ddr_ref_clk),
            .resetn(!ddr_reset_request),.cpu_resetn(!ddr_cpu_reset),
            .scan_resetn(!ddr_pixel_reset),.ready(ddr_calibrated),
        .CPU_AXI_awid({3'b0,bus_awid}),
        .CPU_AXI_awaddr(bus_awaddr),
        .CPU_AXI_awlen(bus_awlen),
        .CPU_AXI_awsize(bus_awsize),
        .CPU_AXI_awburst(bus_awburst),
        .CPU_AXI_awlock(bus_awlock),
        .CPU_AXI_awcache(bus_awcache),
        .CPU_AXI_awprot(bus_awprot),
        .CPU_AXI_awqos(bus_awqos),
        .CPU_AXI_awvalid(bus_awvalid),
        .CPU_AXI_awready(bus_awready),
        .CPU_AXI_wdata(bus_wdata),
        .CPU_AXI_wstrb(bus_wstrb),
        .CPU_AXI_wlast(bus_wlast),
        .CPU_AXI_wvalid(bus_wvalid),
        .CPU_AXI_wready(bus_wready),
        .CPU_AXI_bid(),
        .CPU_AXI_bresp(bus_bresp),
        .CPU_AXI_bvalid(bus_bvalid),
        .CPU_AXI_bready(bus_bready),
        .CPU_AXI_arid({3'b0,bus_arid}),
        .CPU_AXI_araddr(bus_araddr),
        .CPU_AXI_arlen(bus_arlen),
        .CPU_AXI_arsize(bus_arsize),
        .CPU_AXI_arburst(bus_arburst),
        .CPU_AXI_arlock(bus_arlock),
        .CPU_AXI_arcache(bus_arcache),
        .CPU_AXI_arprot(bus_arprot),
        .CPU_AXI_arqos(bus_arqos),
        .CPU_AXI_arvalid(bus_arvalid),
        .CPU_AXI_arready(bus_arready),
        .CPU_AXI_rid(),
        .CPU_AXI_rdata(bus_rdata),
        .CPU_AXI_rresp(bus_rresp),
        .CPU_AXI_rlast(bus_rlast),
        .CPU_AXI_rvalid(bus_rvalid),
        .CPU_AXI_rready(bus_rready),
        .SCAN_AXI_awid({3'b0,scan_awid}),
        .SCAN_AXI_awaddr(scan_awaddr),
        .SCAN_AXI_awlen(scan_awlen),
        .SCAN_AXI_awsize(scan_awsize),
        .SCAN_AXI_awburst(scan_awburst),
        .SCAN_AXI_awlock(scan_awlock),
        .SCAN_AXI_awcache(scan_awcache),
        .SCAN_AXI_awprot(scan_awprot),
        .SCAN_AXI_awqos(scan_awqos),
        .SCAN_AXI_awvalid(scan_awvalid),
        .SCAN_AXI_awready(scan_awready),
        .SCAN_AXI_wdata(scan_wdata),
        .SCAN_AXI_wstrb(scan_wstrb),
        .SCAN_AXI_wlast(scan_wlast),
        .SCAN_AXI_wvalid(scan_wvalid),
        .SCAN_AXI_wready(scan_wready),
        .SCAN_AXI_bid(),
        .SCAN_AXI_bresp(scan_bresp),
        .SCAN_AXI_bvalid(scan_bvalid),
        .SCAN_AXI_bready(scan_bready),
        .SCAN_AXI_arid({3'b0,scan_arid}),
        .SCAN_AXI_araddr(scan_araddr),
        .SCAN_AXI_arlen(scan_arlen),
        .SCAN_AXI_arsize(scan_arsize),
        .SCAN_AXI_arburst(scan_arburst),
        .SCAN_AXI_arlock(scan_arlock),
        .SCAN_AXI_arcache(scan_arcache),
        .SCAN_AXI_arprot(scan_arprot),
        .SCAN_AXI_arqos(scan_arqos),
        .SCAN_AXI_arvalid(scan_arvalid),
        .SCAN_AXI_arready(scan_arready),
        .SCAN_AXI_rid(),
        .SCAN_AXI_rdata(scan_rdata),
        .SCAN_AXI_rresp(scan_rresp),
        .SCAN_AXI_rlast(scan_rlast),
        .SCAN_AXI_rvalid(scan_rvalid),
        .SCAN_AXI_rready(scan_rready),
            .CPU_AXI_arregion(4'b0),.CPU_AXI_awregion(4'b0),
            .SCAN_AXI_arregion(4'b0),.SCAN_AXI_awregion(4'b0),
            .DDR2_0_addr(DDR2_addr),
            .DDR2_0_ba(DDR2_ba),
            .DDR2_0_cas_n(DDR2_cas_n),
            .DDR2_0_ck_n(DDR2_ck_n),
            .DDR2_0_ck_p(DDR2_ck_p),
            .DDR2_0_cke(DDR2_cke),
            .DDR2_0_cs_n(DDR2_cs_n),
            .DDR2_0_dm(DDR2_dm),
            .DDR2_0_dq(DDR2_dq),
            .DDR2_0_dqs_n(DDR2_dqs_n),
            .DDR2_0_dqs_p(DDR2_dqs_p),
            .DDR2_0_odt(DDR2_odt),
            .DDR2_0_ras_n(DDR2_ras_n),
            .DDR2_0_we_n(DDR2_we_n));
    end else begin: g_no_ddr
        assign film_busy=0;assign film_fault=0;
        // 单元/原系统仿真不模拟模拟 PHY；DDR 窗口明确返回错误。
        assign pixel_clk=sys_clk; assign ddr_ref_clk=1'b0;
        assign ddr_clock_locked=1'b1; assign ddr_calibrated=1'b0;

        assign ddr_bresp=0;
        assign ddr_awready=0;
        assign ddr_rlast=0;
        assign ddr_rresp=0;
        assign ddr_arready=0;
        assign ddr_bvalid=0;
        assign ddr_wready=0;

        assign ddr_rvalid=0;
        assign ddr_rdata=0;

        assign scan_bresp=0;
        assign scan_awready=0;
        assign scan_rlast=0;
        assign scan_rresp=0;
        assign scan_arready=0;
        assign scan_bvalid=0;
        assign scan_wready=0;

        assign scan_rvalid=0;
        assign scan_rdata=0;
        assign DDR2_addr=13'b0;
        assign DDR2_ba=3'b0;
        assign DDR2_cas_n=1'b0;
        assign DDR2_ck_n=1'b0;
        assign DDR2_ck_p=1'b0;
        assign DDR2_cke=1'b0;
        assign DDR2_cs_n=1'b0;
        assign DDR2_dm=2'b0;
        assign DDR2_odt=1'b0;
        assign DDR2_ras_n=1'b0;
        assign DDR2_we_n=1'b0;
    end endgenerate

    soc_interconnect #(
        .SLAVE_ENABLE (9'b111111111)
    ) u_soc_interconnect (
        .clk           (sys_clk),
        .reset         (bus_reset),
        .loader_write_enable(loader_active),

        .cpu_req_valid (local_req_valid),
        .cpu_req_ready (local_req_ready),
        .cpu_req_addr  (local_req_addr),
        .cpu_req_write (local_req_write),
        .cpu_req_wdata (local_req_wdata),
        .cpu_req_wstrb (local_req_wstrb),

        .cpu_rsp_valid (local_rsp_valid),
        .cpu_rsp_ready (local_rsp_ready),
        .cpu_rsp_rdata (local_rsp_rdata),
        .cpu_rsp_error (local_rsp_error),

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

        .if_req_valid (bram_if_req_valid),
        .if_req_ready (bram_if_req_ready),
        .if_req_addr  (bram_if_req_addr),

        .if_rsp_valid (bram_if_rsp_valid),
        .if_rsp_ready (bram_if_rsp_ready),
        .if_rsp_rdata (bram_if_rsp_rdata),
        .if_rsp_error (bram_if_rsp_error),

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
    wire [3:0] legacy_r,legacy_g,legacy_b,ddr_r,ddr_g,ddr_b;
    wire legacy_hs,legacy_vs,ddr_hs,ddr_vs,ddr_display_active;
    wire video_select=dev_req_addr[TARGET_GPU*32+12+:20]==20'h00900;
    wire gpu_req_valid,gpu_req_ready,gpu_req_write,gpu_rsp_valid,gpu_rsp_ready,gpu_rsp_error;
    wire [31:0] gpu_req_addr,gpu_rsp_rdata;
    wire [3:0] gpu_req_wstrb;
    wire video_req_ready,video_rsp_valid,video_rsp_error;
    wire [31:0] video_rsp_rdata;
    assign gpu_req_valid=dev_req_valid[TARGET_GPU] && !video_select;
    assign gpu_req_addr=dev_req_addr[TARGET_GPU*32+:32];
    assign gpu_req_write=dev_req_write[TARGET_GPU];
    assign gpu_req_wdata=dev_req_wdata[TARGET_GPU*32+:32];
    assign gpu_req_wstrb=dev_req_wstrb[TARGET_GPU*4+:4];
    assign gpu_rsp_ready=dev_rsp_ready[TARGET_GPU] && !video_select;
    assign dev_req_ready[TARGET_GPU]=video_select?video_req_ready:gpu_req_ready;
    assign dev_rsp_valid[TARGET_GPU]=video_select?video_rsp_valid:gpu_rsp_valid;
    assign dev_rsp_rdata[TARGET_GPU*32+:32]=video_select?video_rsp_rdata:gpu_rsp_rdata;
    assign dev_rsp_error[TARGET_GPU]=video_select?video_rsp_error:gpu_rsp_error;
    // 复用视频寄存器页；只有完整的已握手写事务才能触发播放。
    (* ASYNC_REG="TRUE" *) reg [1:0] down_sync;
    always @(posedge sys_clk) down_sync<=sys_reset?2'b0:{down_sync[0],BTND};
    wire media_write=video_select && dev_req_valid[TARGET_GPU] && video_req_ready &&
                     gpu_req_write && (&gpu_req_wstrb);
    wire pcm_full,pcm_running,pcm_low,pcm_underrun;
    wire [31:0] pcm_played;
    assign film_start=media_write && gpu_req_addr[11:0]==12'h044 && ddr_ready_sync[1];
    boot_pcm soundtrack(.clk(sys_clk),.reset(cpu_reset),
        .push(media_write && gpu_req_addr[11:0]==12'h048),
        .control(media_write && gpu_req_addr[11:0]==12'h04c),
        .data(gpu_req_wdata),.full(pcm_full),.running(pcm_running),
        .underrun(pcm_underrun),.played(pcm_played),.drive_low(pcm_low));
    wire [31:0] nes_status;
    wire nes_active,nes_hs,nes_vs,nes_audio_low;
    wire [11:0] nes_rgb;
    nes_hardware u_nes(.sys_clk(sys_clk),.sys_reset(cpu_reset),
        .pixel_clk(pixel_clk),.pixel_reset(pixel_reset),
        .control_write(media_write && gpu_req_addr[11:0]==12'h078),
        .cartridge_write(media_write && gpu_req_addr[11:0]==12'h07c),
        .pad_write(media_write && gpu_req_addr[11:0]==12'h080),
        .write_data(gpu_req_wdata),.status(nes_status),.active(nes_active),
        .rgb(nes_rgb),.hsync(nes_hs),.vsync(nes_vs),.drive_low(nes_audio_low));
    ddr_video u_ddr_video(.clk(sys_clk),.reset(sys_reset),
        .boot_status({23'b0,1'b1,1'b1,(ENABLE_DDR!=0),down_sync[1],pcm_underrun,pcm_running,pcm_full,film_fault,film_busy}),
        .perf_cycles(perf_cycles),.perf_retired(perf_retired),.perf_mem_wait(perf_mem_wait),
        .perf_mul_wait(perf_mul_wait),.perf_redirects(perf_redirects),.perf_pc(perf_pc),
        .allow_fill(allow_fill),
        .boot_played(pcm_played),.nes_status(nes_status),
        .pixel_clk(pixel_clk),.pixel_reset(pixel_reset),.ddr_ready(ddr_ready_sync[1]),
        .req_valid(dev_req_valid[TARGET_GPU] && video_select),.req_ready(video_req_ready),
        .req_addr(gpu_req_addr),.req_write(gpu_req_write),.req_wdata(gpu_req_wdata),.req_wstrb(gpu_req_wstrb),
        .rsp_valid(video_rsp_valid),.rsp_ready(dev_rsp_ready[TARGET_GPU] && video_select),
        .rsp_rdata(video_rsp_rdata),.rsp_error(video_rsp_error),
        .display_active(ddr_display_active),.vga_r(ddr_r),.vga_g(ddr_g),.vga_b(ddr_b),
        .hsync(ddr_hs),.vsync(ddr_vs),
        .m_awid(scan_awid),
        .m_awaddr(scan_awaddr),
        .m_awlen(scan_awlen),
        .m_awsize(scan_awsize),
        .m_awburst(scan_awburst),
        .m_awlock(scan_awlock),
        .m_awcache(scan_awcache),
        .m_awprot(scan_awprot),
        .m_awqos(scan_awqos),
        .m_awvalid(scan_awvalid),
        .m_awready(scan_awready),
        .m_wdata(scan_wdata),
        .m_wstrb(scan_wstrb),
        .m_wlast(scan_wlast),
        .m_wvalid(scan_wvalid),
        .m_wready(scan_wready),
        .m_bid(scan_bid),
        .m_bresp(scan_bresp),
        .m_bvalid(scan_bvalid),
        .m_bready(scan_bready),
        .m_arid(scan_arid),
        .m_araddr(scan_araddr),
        .m_arlen(scan_arlen),
        .m_arsize(scan_arsize),
        .m_arburst(scan_arburst),
        .m_arlock(scan_arlock),
        .m_arcache(scan_arcache),
        .m_arprot(scan_arprot),
        .m_arqos(scan_arqos),
        .m_arvalid(scan_arvalid),
        .m_arready(scan_arready),
        .m_rid(scan_rid),
        .m_rdata(scan_rdata),
        .m_rresp(scan_rresp),
        .m_rlast(scan_rlast),
        .m_rvalid(scan_rvalid),
        .m_rready(scan_rready));
    // 模式仅在新扫描器帧边界切换；显示器可能需要重新锁定分辨率。
    assign VGA_R=nes_active?nes_rgb[11:8]:ddr_display_active?ddr_r:legacy_r;
    assign VGA_G=nes_active?nes_rgb[7:4]:ddr_display_active?ddr_g:legacy_g;
    assign VGA_B=nes_active?nes_rgb[3:0]:ddr_display_active?ddr_b:legacy_b;
    assign VGA_HS=nes_active?nes_hs:ddr_display_active?ddr_hs:legacy_hs;
    assign VGA_VS=nes_active?nes_vs:ddr_display_active?ddr_vs:legacy_vs;
    gpu_device u_gpu_device (
        .clk(sys_clk),.reset(bus_reset),
        .req_valid(gpu_req_valid),.req_ready(gpu_req_ready),
        .req_addr(gpu_req_addr),.req_write(gpu_req_write),
        .req_wdata(gpu_req_wdata),.req_wstrb(gpu_req_wstrb),
        .rsp_valid(gpu_rsp_valid),.rsp_ready(gpu_rsp_ready),
        .rsp_rdata(gpu_rsp_rdata),.rsp_error(gpu_rsp_error),
        .h_addr(h_addr),.v_addr(v_addr),.vsync(legacy_vs),
        .graphics_enable(graphics_enable),.pixel_data(graphics_pixel_data)
    );

    vga_ctrl u_vga_ctrl (
        .clk        (sys_clk),
        .reset      (bus_reset),
        .pixel_data (pixel_data),

        .h_addr (h_addr),
        .v_addr (v_addr),

        .vga_r (legacy_r),
        .vga_g (legacy_g),
        .vga_b (legacy_b),

        .hsync (legacy_hs),
        .vsync (legacy_vs),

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
    wire [2:0] beep_sound;
    wire beep_low;
    assign AUD_PWM=(nes_active?nes_audio_low:pcm_running?pcm_low:beep_low)?1'b0:1'bz;
    audio_beep u_audio_beep (
        .clk(sys_clk),.reset(cpu_reset),.start(beep_start),.sound(beep_sound),
        .busy(beep_busy),.audio_pwm(),.drive_low(beep_low),.audio_sd(AUD_SD)
    );

    wire signed [15:0] maze_ax, maze_ay;
    wire maze_sample, maze_sensor_ok;
    reg [31:0] maze_sequence, maze_xy;
    always @(posedge sys_clk) begin
        if (sys_reset) begin
            maze_sequence <= 0;
            maze_xy <= 0;
        end else if (maze_sample) begin
            maze_sequence <= maze_sequence == 32'hffffffff ? 32'd1 : maze_sequence + 1;
            maze_xy <= {maze_ay, maze_ax};
        end
    end
    accel_device #(.CLOCK_HZ(`SOC_SYS_CLK_HZ)) u_maze_accel (
        .clk(sys_clk), .reset(sys_reset), .acl_miso(ACL_MISO),
        .acl_sclk(ACL_SCLK), .acl_mosi(ACL_MOSI), .acl_csn(ACL_CSN),
        .accel_x(maze_ax), .accel_y(maze_ay), .accel_z(),
        .sample_valid(maze_sample), .sensor_ok(maze_sensor_ok), .id_error()
    );
    gpio_device u_gpio_device (
        .accel_xy(maze_xy),
        .accel_sequence(maze_sensor_ok ? maze_sequence : 32'd0),
        .clk   (sys_clk),
        .reset (bus_reset),

        .beep_busy (beep_busy),
        .beep_start(beep_start),
        .beep_sound(beep_sound),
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
        .reset (bus_reset),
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
