// 硬件模块 | soc_interconnect.v | 按地址分发访存请求
`include "soc_defs.vh"

module soc_interconnect #(
    // bit0～bit8 分别对应下方定义的九个目标。
    // 未接入的目标应设置为 0，访问时返回错误，不等待响应。
    parameter [8:0] SLAVE_ENABLE = 9'b111111111
)(
    input  wire         clk,
    input  wire         reset,
    input  wire         loader_write_enable, // 仅顶层加载器占有总线时有效

    // ========================================================
    // CPU 数据访问接口
    // ========================================================

    input  wire         cpu_req_valid, // CPU 请求有效
    output wire         cpu_req_ready, // 本模块可以接收请求
    input  wire [31:0]  cpu_req_addr,  // 对齐后的字节地址
    input  wire         cpu_req_write, // 1：写；0：读
    input  wire [31:0]  cpu_req_wdata, // 按字节通道排列的写数据
    input  wire [3:0]   cpu_req_wstrb, // 每一位控制一个字节的写入

    output reg          cpu_rsp_valid, // CPU 响应有效
    input  wire         cpu_rsp_ready, // CPU 可以接收响应
    output reg  [31:0]  cpu_rsp_rdata, // 读取的数据
    output reg          cpu_rsp_error, // 本次访问发生错误

    // ========================================================
    // 九个目标的请求接口
    // 第 i 个目标：
    //   dev_req_valid[i]
    //   dev_req_ready[i]
    //   dev_req_addr [i*32 +: 32]
    //   dev_req_write[i]
    //   dev_req_wdata[i*32 +: 32]
    //   dev_req_wstrb[i*4  +: 4]
    // ========================================================

    output reg  [8:0]   dev_req_valid,
    input  wire [8:0]   dev_req_ready,
    output wire [287:0] dev_req_addr,
    output wire [8:0]   dev_req_write,
    output wire [287:0] dev_req_wdata,
    output wire [35:0]  dev_req_wstrb,

    // ========================================================
    // 九个目标的响应接口
    // 第 i 个目标：
    //   dev_rsp_valid[i]
    //   dev_rsp_ready[i]
    //   dev_rsp_rdata[i*32 +: 32]
    //   dev_rsp_error[i]
    // ========================================================

    input  wire [8:0]   dev_rsp_valid,
    output reg  [8:0]   dev_rsp_ready,
    input  wire [287:0] dev_rsp_rdata,
    input  wire [8:0]   dev_rsp_error
);

    // ========================================================
    // 目标编号
    // ========================================================

    localparam [3:0] TARGET_IMEM    = 4'd0; // 程序存储器数据读端口
    localparam [3:0] TARGET_DMEM    = 4'd1; // 数据 RAM
    localparam [3:0] TARGET_VRAM    = 4'd2; // 字符显存
    localparam [3:0] TARGET_DISPLAY = 4'd3; // 显示控制寄存器
    localparam [3:0] TARGET_KBD     = 4'd4; // 键盘外设
    localparam [3:0] TARGET_GPIO    = 4'd5; // GPIO 外设
    localparam [3:0] TARGET_TIMER   = 4'd6; // 定时器外设
    localparam [3:0] TARGET_UART    = 4'd7; // 串口外设

    localparam [3:0] TARGET_GPU = 4'd8; // 像素显存及图形控制

    // ========================================================
    // 状态定义
    // 每次仅处理一笔事务，收到响应后才接收下一笔请求。
    // ========================================================

    localparam [1:0] IDLE       = 2'd0; // 等待 CPU 请求
    localparam [1:0] SEND_REQ   = 2'd1; // 等待目标接收请求
    localparam [1:0] WAIT_RSP   = 2'd2; // 等待并交付目标响应
    localparam [1:0] ERROR_RSP  = 2'd3; // 交付本模块产生的错误响应

    reg [1:0] state;                   // 当前状态

    // ========================================================
    // 请求寄存器
    // CPU 请求被接收后，保存到事务结束。
    // 不依赖 CPU 后续是否改变请求端口。
    // ========================================================

    reg [31:0] req_addr_reg;           // 当前事务的完整地址
    reg        req_write_reg;         // 当前事务是否为写操作
    reg [31:0] req_wdata_reg;          // 当前事务的写入数据
    reg [3:0]  req_wstrb_reg;          // 当前事务的字节写使能
    reg [3:0]  target_reg;             // 当前事务选中的目标

    // ========================================================
    // 对当前 CPU 请求进行地址译码
    // ========================================================

    reg [3:0] decoded_target;          // 当前地址对应的目标编号
    reg       address_hit;            // 当前地址属于已定义的区域
    wire      request_error;          // 请求不能转发给目标

    always @(*) begin
        decoded_target = TARGET_IMEM;
        address_hit    = 1'b1;

        if ((cpu_req_addr >= `SOC_IMEM_BASE) &&
            (cpu_req_addr < (`SOC_IMEM_BASE + `SOC_IMEM_BYTES))) begin
            decoded_target = TARGET_IMEM;
        end
        else if ((cpu_req_addr >= `SOC_DMEM_BASE) &&
                 (cpu_req_addr < (`SOC_DMEM_BASE + `SOC_DMEM_BYTES))) begin
            decoded_target = TARGET_DMEM;
        end
        else if ((cpu_req_addr >= `SOC_VRAM_BASE) &&
                 (cpu_req_addr < (`SOC_VRAM_BASE + `SOC_VRAM_BYTES))) begin
            decoded_target = TARGET_VRAM;
        end
        else if ((cpu_req_addr >= `SOC_DISPLAY_BASE) &&
                 (cpu_req_addr < (`SOC_DISPLAY_BASE +
                                  `SOC_DISPLAY_BYTES))) begin
            decoded_target = TARGET_DISPLAY;
        end
        else if ((cpu_req_addr >= `SOC_KEYBOARD_BASE) &&
                 (cpu_req_addr < (`SOC_KEYBOARD_BASE +
                                  `SOC_KEYBOARD_BYTES))) begin
            decoded_target = TARGET_KBD;
        end
        else if ((cpu_req_addr >= `SOC_GPIO_BASE) &&
                 (cpu_req_addr < (`SOC_GPIO_BASE + `SOC_GPIO_BYTES))) begin
            decoded_target = TARGET_GPIO;
        end
        else if ((cpu_req_addr >= `SOC_TIMER_BASE) &&
                 (cpu_req_addr < (`SOC_TIMER_BASE + `SOC_TIMER_BYTES))) begin
            decoded_target = TARGET_TIMER;
        end
        else if ((cpu_req_addr >= `SOC_UART_BASE) &&
                 (cpu_req_addr < (`SOC_UART_BASE + `SOC_UART_BYTES))) begin
            decoded_target = TARGET_UART;
        end
        else if (((cpu_req_addr >= 32'h00900000) && (cpu_req_addr < 32'h00901000)) ||
                 ((cpu_req_addr >= `SOC_GPU_BASE) &&
                  (cpu_req_addr < (`SOC_GPU_BASE + `SOC_GPU_BYTES))) ||
                 ((cpu_req_addr >= `SOC_GPU_FB_BASE) &&
                  (cpu_req_addr < (`SOC_GPU_FB_BASE + `SOC_GPU_FB_BYTES)))) begin
            decoded_target = TARGET_GPU;
        end
        else begin
            address_hit = 1'b0;
        end
    end

    // 请求地址必须已经由 CPU 对齐到 4 字节边界。
    // 字节、半字存取通过字节通道和 CPU 内部的选择逻辑完成。
    //
    // 普通软件不能写程序区；独立加载器占有总线时才解除保护。
    // Flash、DDR 等预留区域目前没有命中目标，返回错误。
    assign request_error =
        !address_hit ||
        !SLAVE_ENABLE[decoded_target] ||
        (cpu_req_addr[1:0] != 2'b00) ||
        (cpu_req_write && (decoded_target == TARGET_IMEM) &&
         !loader_write_enable);

    // ========================================================
    // 请求端口输出
    // 地址使用完整系统地址，目标模块自行计算内部偏移。
    // 只有 valid 为 1 的目标才能接收请求并产生副作用。
    // ========================================================

    assign cpu_req_ready = !reset && (state == IDLE);

    assign dev_req_addr  = {9{req_addr_reg}};
    assign dev_req_write = {9{req_write_reg}};
    assign dev_req_wdata = {9{req_wdata_reg}};
    assign dev_req_wstrb = {9{req_wstrb_reg}};

    // ========================================================
    // 请求转发和响应选择
    // ========================================================

    always @(*) begin
        dev_req_valid = 9'b000000000;
        dev_rsp_ready = 9'b000000000;

        cpu_rsp_valid = 1'b0;
        cpu_rsp_rdata = 32'd0;
        cpu_rsp_error = 1'b0;

        if (!reset) begin
            case (state)
                SEND_REQ: begin
                    // 请求只发给当前选中的一个目标。
                    // 目标未 ready 时，保持 valid 和请求内容。
                    dev_req_valid[target_reg] = 1'b1;
                end

                WAIT_RSP: begin
                    // 将目标的响应交给 CPU。
                    // CPU 未 ready 时，由目标保持响应内容。
                    cpu_rsp_valid =
                        dev_rsp_valid[target_reg];

                    if (dev_rsp_valid[target_reg]) begin
                        cpu_rsp_rdata =
                            dev_rsp_rdata[target_reg * 32 +: 32];

                        cpu_rsp_error =
                            dev_rsp_error[target_reg];
                    end

                    dev_rsp_ready[target_reg] = cpu_rsp_ready;
                end

                ERROR_RSP: begin
                    // 非法地址、未接入目标等情况在本地完成响应。
                    // 不向任何目标发送请求。
                    cpu_rsp_valid = 1'b1;
                    cpu_rsp_rdata = 32'd0;
                    cpu_rsp_error = 1'b1;
                end

                default: begin
                    // IDLE 状态没有外设请求或 CPU 响应。
                end
            endcase
        end
    end

    // ========================================================
    // 事务状态控制
    // ========================================================

    always @(posedge clk) begin
        if (reset) begin
            state         <= IDLE;

            req_addr_reg  <= 32'd0;
            req_write_reg <= 1'b0;
            req_wdata_reg <= 32'd0;
            req_wstrb_reg <= 4'd0;
            target_reg    <= TARGET_IMEM;
        end
        else begin
            case (state)
                IDLE: begin
                    if (cpu_req_valid && cpu_req_ready) begin
                        // 本上升沿接收 CPU 请求。
                        req_addr_reg  <= cpu_req_addr;
                        req_write_reg <= cpu_req_write;
                        req_wdata_reg <= cpu_req_wdata;
                        req_wstrb_reg <= cpu_req_wstrb;
                        target_reg    <= decoded_target;

                        if (request_error)
                            state <= ERROR_RSP;
                        else
                            state <= SEND_REQ;
                    end
                end

                SEND_REQ: begin
                    if (dev_req_valid[target_reg] &&
                        dev_req_ready[target_reg]) begin
                        // 请求已被目标接收，停止继续发送。
                        // 防止等待响应时重复执行写操作。
                        state <= WAIT_RSP;
                    end
                end

                WAIT_RSP: begin
                    if (cpu_rsp_valid && cpu_rsp_ready) begin
                        // CPU 已接收本次响应，可以开始下一笔事务。
                        state <= IDLE;
                    end
                end

                ERROR_RSP: begin
                    if (cpu_rsp_valid && cpu_rsp_ready) begin
                        state <= IDLE;
                    end
                end

                default: begin
                    state <= IDLE;
                end
            endcase
        end
    end

endmodule