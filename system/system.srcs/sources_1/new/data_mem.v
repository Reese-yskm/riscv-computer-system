`include "soc_defs.vh"

module data_mem #(
    parameter INIT_FILE = "terminal_data.mem"
) 
(
    input  wire        clk,
    input  wire        reset,

    // ========================================================
    // 请求接口
    // 连接 soc_interconnect 的 1 号目标。
    // 地址由 CPU 对齐到 4 字节边界。
    // ========================================================

    input  wire        req_valid,  // 访问请求有效
    output wire        req_ready,  // 可以接收访问请求
    input  wire [31:0] req_addr,   // 完整系统字节地址
    input  wire        req_write,  // 1：写；0：读
    input  wire [31:0] req_wdata,  // 按字节通道排列的写数据
    input  wire [3:0]  req_wstrb,  // 每一位控制一个字节的写入

    // ========================================================
    // 响应接口
    // 读、写操作都返回一次响应。
    // ========================================================

    output reg         rsp_valid, // 本次访问响应有效
    input  wire        rsp_ready, // 互连可以接收响应
    output wire [31:0] rsp_rdata, // 读取的完整 32 位数据
    output reg         rsp_error  // 本次访问发生错误
);

    // ========================================================
    // 数据存储阵列
    // 32768 个 32 位单元，共 128 KiB。
    // ========================================================

    (* ram_style = "block" *)
    reg [31:0] ram [0:`SOC_DMEM_WORDS-1];

    integer i;

    initial begin
        // data.mem is a complete 32768-word image, zero padded by gen_mem.py.
        if (INIT_FILE != "")
            $readmemh(INIT_FILE, ram);
//        // 给仿真开始及 FPGA 配置后的 RAM 提供确定的初值。
//        // 按钮复位不会重新执行这里的初始化。
//        // 程序所需的全局变量恢复和 BSS 清零仍由启动软件完成。
//        for (i = 0; i < `SOC_DMEM_WORDS; i = i + 1)
//            ram[i] = 32'd0;
    end

    // ========================================================
    // 地址检查与内部索引
    // ========================================================

    wire        address_ok;       // 地址位于数据 RAM 且按字对齐
    wire [31:0] byte_offset;      // 相对于数据 RAM 起始地址的偏移
    wire [14:0] word_index;       // 32 位存储单元的索引

    assign address_ok =
        (req_addr >= `SOC_DMEM_BASE) &&
        (req_addr < (`SOC_DMEM_BASE + `SOC_DMEM_BYTES)) &&
        (req_addr[1:0] == 2'b00);

    assign byte_offset = req_addr - `SOC_DMEM_BASE;

    // 128 KiB 需要 17 位字节偏移。
    // 每个单元有 4 字节，去掉最低两位得到 15 位字索引。
    assign word_index = byte_offset[16:2];

    // ========================================================
    // 请求握手
    // 每次只处理一笔事务。
    // 旧响应交付后，下一周期才能接收新请求。
    // ========================================================

    wire accept;                  // 本周期接收到访问请求
    wire access_ram;              // 本周期允许实际访问 RAM

    assign req_ready = !reset && !rsp_valid;

    assign accept = req_valid && req_ready;

    // 非法请求仍会返回错误响应，但不会实际读写 RAM。
    assign access_ram = accept && address_ok;

    // ========================================================
    // RAM 同步读写
    // 只有请求被接收的上升沿才执行一次操作。
    // 等待响应期间不重复读取或写入。
    // ========================================================

    reg [31:0] read_data;          // 同步读取的完整 32 位数据

    always @(posedge clk) begin
        if (access_ram) begin
            if (req_write) begin
                // 小端排列：
                // bit[7:0]   对应 req_addr + 0
                // bit[15:8]  对应 req_addr + 1
                // bit[23:16] 对应 req_addr + 2
                // bit[31:24] 对应 req_addr + 3

                if (req_wstrb[0])
                    ram[word_index][7:0] <= req_wdata[7:0];

                if (req_wstrb[1])
                    ram[word_index][15:8] <= req_wdata[15:8];

                if (req_wstrb[2])
                    ram[word_index][23:16] <= req_wdata[23:16];

                if (req_wstrb[3])
                    ram[word_index][31:24] <= req_wdata[31:24];
            end
            else begin
                // 读取完整的 32 位字。
                // 字节选择、半字选择和符号扩展由 CPU 完成。
                read_data <= ram[word_index];
            end
        end
    end

    // ========================================================
    // 响应控制
    // 响应未被接收时，保持 valid、error 和读取结果。
    // ========================================================

    reg response_is_read;         // 当前响应对应的是读操作

    always @(posedge clk) begin
        if (reset) begin
            rsp_valid        <= 1'b0;
            rsp_error        <= 1'b0;
            response_is_read <= 1'b0;
        end
        else begin
            if (accept) begin
                rsp_valid        <= 1'b1;
                rsp_error        <= !address_ok;
                response_is_read <= !req_write;
            end
            else if (rsp_valid && rsp_ready) begin
                rsp_valid        <= 1'b0;
                rsp_error        <= 1'b0;
                response_is_read <= 1'b0;
            end
        end
    end

    // 只有成功的读响应才输出 RAM 数据。
    // 写响应、错误响应或没有响应时，数据输出为 0。
    assign rsp_rdata =
        (rsp_valid && !rsp_error && response_is_read)
        ? read_data
        : 32'd0;

endmodule