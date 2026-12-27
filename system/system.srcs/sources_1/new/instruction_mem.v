// 硬件模块 | instruction_mem.v | 提供指令 BRAM
`include "soc_defs.vh"

module instruction_mem #(
    // 程序初始化文件路径。
    // 默认加载软件生成的 32 位十六进制文件，空字符串时填充 NOP。
    parameter INIT_FILE = "instruction.mem"
)(
    input  wire        clk,
    input  wire        reset,
    input  wire        loader_write_enable, // 仅 CPU 保持复位的加载模式允许写入

    // ========================================================
    // CPU 取指端口
    // ========================================================

    input  wire        if_req_valid, // CPU 取指请求有效
    output wire        if_req_ready, // 可以接收取指请求
    input  wire [31:0] if_req_addr,  // 指令的完整字节地址

    output reg         if_rsp_valid, // 取指响应有效
    input  wire        if_rsp_ready, // CPU 可以接收取指响应
    output wire [31:0] if_rsp_rdata, // 读取的 32 位指令
    output reg         if_rsp_error, // 取指地址错误

    // ========================================================
    // 数据访问端口
    // 连接 soc_interconnect 的 0 号目标。
    // 普通软件只读；独立加载器使用此端口写入和读回校验。
    // ========================================================

    input  wire        data_req_valid, // 数据访问请求有效
    output wire        data_req_ready, // 可以接收数据访问请求
    input  wire [31:0] data_req_addr,  // 完整系统字节地址
    input  wire        data_req_write, // 普通软件写请求返回错误
    input  wire [31:0] data_req_wdata, // 加载器写入数据
    input  wire [3:0]  data_req_wstrb, // 加载器要求完整字写入

    output reg         data_rsp_valid, // 数据访问响应有效
    input  wire        data_rsp_ready, // 互连可以接收响应
    output wire [31:0] data_rsp_rdata, // 读取的 32 位数据
    output reg         data_rsp_error  // 地址或访问类型错误
);

    // ========================================================
    // 程序存储阵列
    // 16384 个 32 位单元，共 64 KiB。
    // 两个同步读端口访问同一份存储内容。
    // ========================================================

    (* ram_style = "block" *)
    reg [31:0] ram [0:`SOC_IMEM_WORDS-1];

    integer i;

    initial begin
        // 未加载程序的位置填入 RV32I 的 NOP 指令。
        // NOP 对应 addi x0, x0, 0。
        if (INIT_FILE != "")
            $readmemh(INIT_FILE, ram);
        else begin
            for (i = 0; i < `SOC_IMEM_WORDS; i = i + 1)
                ram[i] = 32'h0000_0013;
        end
        
    end

    // ========================================================
    // 地址检查及存储索引
    // ========================================================

    wire        if_address_ok;        // 取指地址合法
    wire        data_address_ok;      // 数据读取地址合法

    wire [31:0] if_byte_offset;       // 取指地址相对存储器的偏移
    wire [31:0] data_byte_offset;     // 数据地址相对存储器的偏移

    wire [13:0] if_word_index;        // 取指端口的 32 位字索引
    wire [13:0] data_word_index;      // 数据端口的 32 位字索引

    assign if_address_ok =
        (if_req_addr >= `SOC_IMEM_BASE) &&
        (if_req_addr < (`SOC_IMEM_BASE + `SOC_IMEM_BYTES)) &&
        (if_req_addr[1:0] == 2'b00);

    assign data_address_ok =
        (data_req_addr >= `SOC_IMEM_BASE) &&
        (data_req_addr < (`SOC_IMEM_BASE + `SOC_IMEM_BYTES)) &&
        (data_req_addr[1:0] == 2'b00);

    assign if_byte_offset   = if_req_addr   - `SOC_IMEM_BASE;
    assign data_byte_offset = data_req_addr - `SOC_IMEM_BASE;

    // 每个单元保存 4 字节，所以去掉字节地址的最低两位。
    assign if_word_index   = if_byte_offset[15:2];
    assign data_word_index = data_byte_offset[15:2];

    // ========================================================
    // 握手控制
    // 每个端口各自最多保存一笔未完成事务。
    // 旧响应交付后，下一周期才接收新请求。
    // ========================================================

    wire if_accept;                   // 本周期接收取指请求
    wire data_accept;                 // 本周期接收数据请求

    assign if_req_ready =
        !reset && (!if_rsp_valid || if_rsp_ready);

    assign data_req_ready =
        !reset && !data_rsp_valid;

    assign if_accept =
        if_req_valid && if_req_ready;

    assign data_accept =
        data_req_valid && data_req_ready;

    // ========================================================
    // 同步读端口
    // 不复位 RAM 或读数据寄存器，复位只清除响应状态。
    // 有效响应由下方的 valid 和 error 信号控制。
    // ========================================================

    reg [31:0] if_read_data;           // 取指端口读出的内容
    reg data_response_write;
    reg [31:0] data_read_data;         // 数据端口读出的内容

    always @(posedge clk) begin
        if (if_accept)
            if_read_data <= ram[if_word_index];
    end

    always @(posedge clk) begin
        if (data_accept) begin
            data_read_data <= ram[data_word_index];
            if(data_address_ok && data_req_write && loader_write_enable &&
               data_req_wstrb==4'b1111)
                ram[data_word_index] <= data_req_wdata;
        end
    end

    // 非法地址仍可能触发一次内部读取，但结果不会对外有效。
    // 写入必须同时通过地址、加载模式及完整写使能检查。
    assign if_rsp_rdata =
        (if_rsp_valid && !if_rsp_error)
        ? if_read_data
        : 32'd0;

    assign data_rsp_rdata =
        (data_rsp_valid && !data_rsp_error && !data_response_write)
        ? data_read_data
        : 32'd0;

    // ========================================================
    // 取指响应状态
    // 响应未被 CPU 接收时，valid、error 和数据保持不变。
    // ========================================================

    always @(posedge clk) begin
        if (reset) begin
            if_rsp_valid <= 1'b0;
            if_rsp_error <= 1'b0;
        end
        else begin
            if (if_accept) begin
                if_rsp_valid <= 1'b1;
                if_rsp_error <= !if_address_ok;
            end
            else if (if_rsp_valid && if_rsp_ready) begin
                if_rsp_valid <= 1'b0;
                if_rsp_error <= 1'b0;
            end
        end
    end

    // ========================================================
    // 数据访问响应状态
    // 普通软件写入被拒绝；加载器全字写入产生正常完成响应。
    // ========================================================

    always @(posedge clk) begin
        if (reset) begin
            data_rsp_valid <= 1'b0;
            data_rsp_error <= 1'b0;
            data_response_write <= 1'b0;
        end
        else begin
            if (data_accept) begin
                data_rsp_valid <= 1'b1;
                data_response_write <= data_req_write;

                data_rsp_error <=
                    !data_address_ok ||
                    (data_req_write && (!loader_write_enable ||
                                        data_req_wstrb!=4'b1111));
            end
            else if (data_rsp_valid && data_rsp_ready) begin
                data_rsp_valid <= 1'b0;
                data_rsp_error <= 1'b0;
            end
        end
    end

endmodule