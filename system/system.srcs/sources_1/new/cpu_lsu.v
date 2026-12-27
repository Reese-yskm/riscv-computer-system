// 硬件模块 | cpu_lsu.v | 处理访存对齐和字节选通
// ============================================================
// CPU Load/Store 访问单元
//
// 功能：
// 1. 接收 MEM 阶段的一次 load/store 操作。
// 2. 检查访问类型及自然对齐要求。
// 3. 将访问地址对齐到 4 字节边界。
// 4. 整理 store 的字节通道和写使能。
// 5. 通过统一总线接口发送一次请求，等待完成。
// 6. 对 load 返回值进行字节选择和符号扩展。
// 7. 保持结果，直到 CPU 接收。
//
// op_memop 编码：
// 000：LB / SB
// 001：LH / SH
// 010：LW / SW
// 100：LBU，仅允许读取
// 101：LHU，仅允许读取
//
// 对齐要求：
// 字节访问：地址任意。
// 半字访问：地址最低位必须为 0。
// 整字访问：地址最低两位必须为 00。
// 不支持跨字拼接的未对齐访问。
//
// 总线数据排列：
// 小端模式。
// 总线地址始终按 4 字节对齐。
// store 数据根据原始地址最低两位移动到对应字节通道。
// load 读取完整的 32 位字，再选择所需字节并扩展。
//
// result_fault：
// 00：成功。
// 01：地址未自然对齐。
// 10：访存类型不支持。
// 11：下游总线返回错误。
//
// 对齐或类型错误在本模块内直接完成，不发送总线请求。
// store 也必须等待总线响应，成功时结果数据为 0。
//
// 每次最多处理一笔操作。
// 请求被总线接收后，不再重复发送。
// 结果未被 CPU 接收时，保持结果不变。
//
// CPU 必须保证送来的操作属于有效且允许执行的指令。
// 已经交付总线的请求不能通过普通分支冲刷取消。
// reset 仅用于整个系统共同复位。
// ============================================================

module cpu_lsu (
    input  wire        clk,
    input  wire        reset,

    // ========================================================
    // CPU MEM 阶段输入
    // op_valid && op_ready 时接收一次操作。
    // ========================================================

    input  wire        op_valid,   // MEM 阶段有待执行的访存操作
    output wire        op_ready,   // 可以接收该操作
    input  wire        op_write,   // 1：store；0：load
    input  wire [31:0] op_addr,    // ALU 计算的原始字节地址
    input  wire [31:0] op_wdata,   // store 的原始 rs2 数据
    input  wire [2:0]  op_memop,   // 访问类型，使用 funct3 编码

    // ========================================================
    // 返回 CPU MEM 阶段
    // result_valid && result_ready 时交付一次结果。
    // ========================================================

    output wire        result_valid, // 本次操作完成
    input  wire        result_ready, // CPU 可以接收结果
    output wire [31:0] result_rdata, // 扩展后的 load 数据
    output wire        result_error, // 本次操作失败
    output wire [1:0]  result_fault, // 错误分类

    // ========================================================
    // 总线请求接口
    // 连接 soc_interconnect 的 CPU 数据请求端口。
    // ========================================================

    output wire        bus_req_valid,
    input  wire        bus_req_ready,
    output wire [31:0] bus_req_addr,
    output wire        bus_req_write,
    output wire [31:0] bus_req_wdata,
    output wire [3:0]  bus_req_wstrb,

    // ========================================================
    // 总线响应接口
    // ========================================================

    input  wire        bus_rsp_valid,
    output wire        bus_rsp_ready,
    input  wire [31:0] bus_rsp_rdata,
    input  wire        bus_rsp_error
);

    // ========================================================
    // 状态定义
    // ========================================================

    localparam [1:0] IDLE       = 2'd0; // 等待 MEM 阶段操作
    localparam [1:0] SEND_REQ   = 2'd1; // 等待总线接收请求
    localparam [1:0] WAIT_RSP   = 2'd2; // 等待总线响应
    localparam [1:0] HOLD_RESULT = 2'd3; // 等待 CPU 接收结果

    localparam [1:0] FAULT_NONE  = 2'b00;
    localparam [1:0] FAULT_ALIGN = 2'b01;
    localparam [1:0] FAULT_TYPE  = 2'b10;
    localparam [1:0] FAULT_BUS   = 2'b11;

    reg [1:0] state;              // 当前访存状态

    // ========================================================
    // 输入操作检查和 store 数据整理
    // ========================================================

    reg        operation_ok;      // 访问类型受支持
    reg        misaligned;        // 地址未自然对齐
    reg [3:0]  prepared_wstrb;    // 整理后的字节写使能

    wire [4:0]  byte_shift;       // 地址偏移对应的移位位数
    wire [31:0] prepared_wdata;   // 整理后的写入数据

    // 地址偏移为 0、1、2、3 时，分别移动 0、8、16、24 位。
    assign byte_shift = {op_addr[1:0], 3'b000};

    assign prepared_wdata = op_wdata << byte_shift;

    always @(*) begin
        operation_ok   = 1'b1;
        misaligned     = 1'b0;
        prepared_wstrb = 4'b0000;

        case (op_memop)
            3'b000: begin
                // LB / SB：任意字节地址都合法。
                if (op_write)
                    prepared_wstrb = 4'b0001 << op_addr[1:0];
            end

            3'b001: begin
                // LH / SH：地址必须是 2 字节对齐。
                misaligned = op_addr[0];

                if (op_write)
                    prepared_wstrb = 4'b0011 << op_addr[1:0];
            end

            3'b010: begin
                // LW / SW：地址必须是 4 字节对齐。
                misaligned = (op_addr[1:0] != 2'b00);

                if (op_write)
                    prepared_wstrb = 4'b1111;
            end

            3'b100: begin
                // LBU：只允许读取。
                operation_ok = !op_write;
            end

            3'b101: begin
                // LHU：只允许读取，并要求半字对齐。
                operation_ok = !op_write;
                misaligned   = op_addr[0];
            end

            default: begin
                operation_ok = 1'b0;
            end
        endcase
    end

    // ========================================================
    // 当前操作的保存寄存器
    // 等待期间不依赖 CPU 输入是否发生变化。
    // ========================================================

    reg [31:0] addr_reg;          // 按 4 字节对齐后的地址
    reg        write_reg;         // 当前操作是否为 store
    reg [31:0] wdata_reg;         // 按字节通道排列的写入数据
    reg [3:0]  wstrb_reg;         // 字节写使能

    reg [1:0]  offset_reg;        // 原始地址最低两位
    reg [2:0]  memop_reg;         // 当前操作的访问类型

    reg [31:0] result_data_reg;   // 已完成操作的结果
    reg [1:0]  fault_reg;         // 已完成操作的错误分类

    // ========================================================
    // 请求与响应接口输出
    // ========================================================

    wire op_accept;

    assign op_ready = !reset && (state == IDLE);

    assign op_accept = op_valid && op_ready;

    assign bus_req_valid = !reset && (state == SEND_REQ);

    assign bus_req_addr  = addr_reg;
    assign bus_req_write = write_reg;
    assign bus_req_wdata = wdata_reg;
    assign bus_req_wstrb = wstrb_reg;

    assign bus_rsp_ready = !reset && (state == WAIT_RSP);

    assign result_valid = !reset && (state == HOLD_RESULT);

    assign result_fault =
        result_valid ? fault_reg : FAULT_NONE;

    assign result_error =
        result_valid && (fault_reg != FAULT_NONE);

    assign result_rdata =
        (result_valid && (fault_reg == FAULT_NONE))
        ? result_data_reg
        : 32'd0;

    // ========================================================
    // load 数据选择和扩展
    // 使用已保存的原始地址偏移及访存类型。
    // ========================================================

    wire [4:0]  read_shift;       // 读取结果需要右移的位数
    wire [31:0] shifted_rdata;    // 目标字节移动到最低位后的数据

    reg  [31:0] extended_rdata;   // 进行符号或零扩展后的结果

    assign read_shift = {offset_reg, 3'b000};

    assign shifted_rdata = bus_rsp_rdata >> read_shift;

    always @(*) begin
        extended_rdata = 32'd0;

        case (memop_reg)
            3'b000: begin
                // LB：8 位有符号数扩展为 32 位。
                extended_rdata = {
                    {24{shifted_rdata[7]}},
                    shifted_rdata[7:0]
                };
            end

            3'b001: begin
                // LH：16 位有符号数扩展为 32 位。
                extended_rdata = {
                    {16{shifted_rdata[15]}},
                    shifted_rdata[15:0]
                };
            end

            3'b010: begin
                // LW：合法地址已经按 4 字节对齐。
                extended_rdata = bus_rsp_rdata;
            end

            3'b100: begin
                // LBU：8 位无符号数零扩展。
                extended_rdata = {
                    24'd0,
                    shifted_rdata[7:0]
                };
            end

            3'b101: begin
                // LHU：16 位无符号数零扩展。
                extended_rdata = {
                    16'd0,
                    shifted_rdata[15:0]
                };
            end

            default: begin
                extended_rdata = 32'd0;
            end
        endcase
    end

    // ========================================================
    // 访存事务状态控制
    // ========================================================

    always @(posedge clk) begin
        if (reset) begin
            state           <= IDLE;

            addr_reg        <= 32'd0;
            write_reg       <= 1'b0;
            wdata_reg       <= 32'd0;
            wstrb_reg       <= 4'd0;

            offset_reg      <= 2'd0;
            memop_reg       <= 3'd0;

            result_data_reg <= 32'd0;
            fault_reg       <= FAULT_NONE;
        end
        else begin
            case (state)
                IDLE: begin
                    if (op_accept) begin
                        addr_reg   <= {op_addr[31:2], 2'b00};
                        write_reg  <= op_write;
                        wdata_reg  <= prepared_wdata;
                        wstrb_reg  <= prepared_wstrb;

                        offset_reg <= op_addr[1:0];
                        memop_reg  <= op_memop;

                        result_data_reg <= 32'd0;

                        if (!operation_ok) begin
                            fault_reg <= FAULT_TYPE;
                            state     <= HOLD_RESULT;
                        end
                        else if (misaligned) begin
                            fault_reg <= FAULT_ALIGN;
                            state     <= HOLD_RESULT;
                        end
                        else begin
                            fault_reg <= FAULT_NONE;
                            state     <= SEND_REQ;
                        end
                    end
                end

                SEND_REQ: begin
                    if (bus_req_valid && bus_req_ready) begin
                        // 请求交付后立即停止发送，避免重复写入。
                        state <= WAIT_RSP;
                    end
                end

                WAIT_RSP: begin
                    if (bus_rsp_valid && bus_rsp_ready) begin
                        if (bus_rsp_error) begin
                            fault_reg       <= FAULT_BUS;
                            result_data_reg <= 32'd0;
                        end
                        else begin
                            fault_reg <= FAULT_NONE;

                            if (write_reg)
                                result_data_reg <= 32'd0;
                            else
                                result_data_reg <= extended_rdata;
                        end

                        state <= HOLD_RESULT;
                    end
                end

                HOLD_RESULT: begin
                    if (result_valid && result_ready) begin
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