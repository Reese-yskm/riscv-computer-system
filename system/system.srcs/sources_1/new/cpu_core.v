// 硬件模块 | cpu_core.v | 协调五级流水线、前递和停顿
`include "soc_defs.vh"

// ============================================================
// RV32IM 五级流水线 CPU
//
// 流水线：
// IF：cpu_fetch，负责握手取指及跳转后旧结果丢弃。
// ID：指令译码、立即数生成、读取寄存器。
// EX：操作数前转、ALU 运算、分支判断、多周期乘除法。
// MEM：通过 cpu_lsu 完成 load/store。
// WB：写回通用寄存器。
//
// 所有流水线寄存器统一在 clk 上升沿更新。
//
// 外部接口：
// if_*：连接 BRAM/DDR 取指路由，DDR 由外部 I-Cache 管理。
// data_*：连接 soc_interconnect 的 CPU 数据访问端口。
// 所有接口都允许接收方等待，不假设固定响应周期。
//
// 流水线控制：
// 每一级使用 valid 标记是否包含有效指令。
// MEM 等待访存时保留当前指令，并向前级施加背压。
// WB 每周期可以提交一条指令，不设置外部背压。
// EX 乘除法只启动一次，结果完成且 MEM 可接收后才向后交付。
// 等待期间保留 EX 指令并阻塞年轻指令，较老 MEM/WB 可继续完成。
// 气泡和被冲刷的指令不会产生寄存器或存储器副作用。
//
// 数据依赖：
// EX 优先使用 MEM 前转，其次使用 WB 前转。
// load 数据未返回时，不允许依赖者进入 MEM。
// EX 被阻塞时，保存已经获得的前转值，防止来源离开流水线。
// 寄存器堆内部另外提供 WB 到 ID 的同周期写回旁路。
//
// 跳转：
// 在有效 EX 指令能够进入 MEM 时确认跳转。
// 冲刷 ID 和即将进入 EX 的年轻指令，并通知 cpu_fetch。
// cpu_fetch 负责处理尚未完成的旧路径取指。
// 跳转目标未按 4 字节对齐时，不跳转，形成错误指令。
//
// 访存顺序：
// 数据访问只由 MEM 中的有效指令发起。
// 每笔访问必须完成后，MEM 才允许下一条指令进入。
// 因此 FENCE 在本基础结构中可按无副作用指令通过，
// 不会越过尚未完成的前序 load/store。
// 后续加入 Cache、写缓冲或乱序访问时需要重新实现屏障控制。
//
// 错误处理：
// 当前实现精确停止和诊断，不实现 CSR、异常入口或 mret。
// 出错指令到达 MEM 并完成必要等待后停止 CPU。
// 更老的 WB 指令仍可在停止当周期完成写回。
// 出错指令及其后的指令不提交。
// 停止后只能通过系统复位重新启动。
//
// 乘除法：
// MUL、MULH、MULHSU、MULHU、DIV、DIVU、REM、REMU 全部支持。
// 操作数先经过原有 MEM/WB 前转，再交给 muldiv_unit 锁存。
// 除零及有符号除法溢出返回 ISA 规定结果，不作为异常停止。
// 乘除法结果沿用 MEM/WB 和前转通路，不直接写寄存器堆。
// 较老指令故障及系统复位会清除未完成运算。
// 分支也在 EX，跳转时年轻指令尚不能启动乘除法。
//
// fault_cause：
//  0：无错误
//  1：取指地址未对齐
//  2：取指总线错误
//  3：非法或未支持指令
//  4：ECALL
//  5：EBREAK
//  6：跳转目标未对齐
//  7：load 地址未对齐
//  8：store 地址未对齐
//  9：数据总线错误
// 10：访存类型错误
//
// fault_pc：出错指令的 PC。
// fault_value：错误相关的地址或指令编码。
//
// commit_valid、commit_pc、commit_instr 是提交观察接口。
// 只用于后续调试，不参与 CPU 执行控制。
// ============================================================

module cpu_core (
    input  wire        clk,
    input  wire        reset,

    // ========================================================
    // 取指接口
    // ========================================================

    output wire        if_req_valid,
    input  wire        if_req_ready,
    output wire [31:0] if_req_addr,

    input  wire        if_rsp_valid,
    output wire        if_rsp_ready,
    input  wire [31:0] if_rsp_rdata,
    input  wire        if_rsp_error,

    // ========================================================
    // 数据访问接口
    // ========================================================

    output wire        data_req_valid,
    input  wire        data_req_ready,
    output wire [31:0] data_req_addr,
    output wire        data_req_write,
    output wire [31:0] data_req_wdata,
    output wire [3:0]  data_req_wstrb,

    input  wire        data_rsp_valid,
    output wire        data_rsp_ready,
    input  wire [31:0] data_rsp_rdata,
    input  wire        data_rsp_error,

    // ========================================================
    // 停止和错误诊断
    // ========================================================

    output reg         halted,
    output reg  [3:0]  fault_cause,
    output reg  [31:0] fault_pc,
    output reg  [31:0] fault_value,

    // ========================================================
    // 指令提交观察接口
    // ========================================================

    output wire        commit_valid,
    output wire [31:0] commit_pc,
    output wire [31:0] commit_instr,
    output reg [31:0] perf_cycles,perf_retired,perf_mem_wait,perf_mul_wait,perf_redirects,
    output reg [31:0] perf_pc,
    output wire        icache_invalidate // FENCE.I：清除缓存并重取后续指令
);

    // ========================================================
    // 错误编码
    // ========================================================

    localparam [3:0] FAULT_NONE        = 4'd0;
    localparam [3:0] FAULT_IF_ALIGN    = 4'd1;
    localparam [3:0] FAULT_IF_BUS      = 4'd2;
    localparam [3:0] FAULT_ILLEGAL     = 4'd3;
    localparam [3:0] FAULT_ECALL       = 4'd4;
    localparam [3:0] FAULT_EBREAK      = 4'd5;
    localparam [3:0] FAULT_JUMP_ALIGN  = 4'd6;
    localparam [3:0] FAULT_LOAD_ALIGN  = 4'd7;
    localparam [3:0] FAULT_STORE_ALIGN = 4'd8;
    localparam [3:0] FAULT_DATA_BUS    = 4'd9;
    localparam [3:0] FAULT_MEM_TYPE    = 4'd10;

    // ========================================================
    // 流水级控制信号
    // fire 表示当前上升沿该级指令向后一级交付。
    // ready 表示该级能够接收新指令。
    // ========================================================

    wire id_fire;
    wire ex_fire;
    wire mem_fire;

    wire id_ready;
    wire ex_ready;
    wire mem_ready;

    wire redirect_valid;
    wire [31:0] redirect_pc;

    wire mem_fault_event;

    // ========================================================
    // IF：取指单元
    // ========================================================

    wire        fetch_valid;
    wire        fetch_ready;
    wire [31:0] fetch_pc;
    wire [31:0] fetch_instr;
    wire        fetch_error;
    wire [1:0]  fetch_fault;

    cpu_fetch u_cpu_fetch (
        .clk            (clk),
        .reset          (reset),

        .fetch_enable   (!halted && !mem_fault_event),

        .redirect_valid (redirect_valid),
        .redirect_pc    (redirect_pc),

        .instr_valid    (fetch_valid),
        .instr_ready    (fetch_ready),
        .instr_pc       (fetch_pc),
        .instr_data     (fetch_instr),
        .instr_error    (fetch_error),
        .instr_fault    (fetch_fault),

        .imem_req_valid (if_req_valid),
        .imem_req_ready (if_req_ready),
        .imem_req_addr  (if_req_addr),

        .imem_rsp_valid (if_rsp_valid),
        .imem_rsp_ready (if_rsp_ready),
        .imem_rsp_rdata (if_rsp_rdata),
        .imem_rsp_error (if_rsp_error)
    );

    // ========================================================
    // IF/ID 寄存器
    // ========================================================

    reg        ID_valid;         // ID 级包含有效指令
    reg [31:0] ID_pc;            // ID 指令 PC
    reg [31:0] ID_instr;         // ID 指令编码
    reg        ID_fetch_error;   // 该指令存在取指错误
    reg [1:0]  ID_fetch_fault;   // 取指错误分类

    assign id_ready = !ID_valid || id_fire;

    assign fetch_ready =
        !reset &&
        !halted &&
        !mem_fault_event &&
        !redirect_valid &&
        id_ready;

    always @(posedge clk) begin
        if (reset) begin
            ID_valid       <= 1'b0;
            ID_pc          <= 32'd0;
            ID_instr       <= 32'h0000_0013;
            ID_fetch_error <= 1'b0;
            ID_fetch_fault <= 2'd0;
        end
        else if (halted || mem_fault_event || redirect_valid) begin
            ID_valid <= 1'b0;
        end
        else if (id_ready) begin
            ID_valid <= fetch_valid && fetch_ready;

            if (fetch_valid && fetch_ready) begin
                ID_pc          <= fetch_pc;
                ID_instr       <= fetch_instr;
                ID_fetch_error <= fetch_error;
                ID_fetch_fault <= fetch_fault;
            end
        end
    end

    // ========================================================
    // ID：译码与立即数
    // ========================================================

    wire [4:0] ID_rs1;
    wire [4:0] ID_rs2;
    wire [4:0] ID_rd;

    wire [2:0] ID_ExtOP;
    wire       ID_RegWr;
    wire       ID_ALUAsrc;
    wire [1:0] ID_ALUBsrc;
    wire [3:0] ID_ALUctr;
    wire [2:0] ID_Branch;
    wire       ID_MemtoReg;
    wire       ID_MemWr;
    wire [2:0] ID_MemOP;

    wire       ID_use_rs1;
    wire       ID_use_rs2;
    wire       ID_illegal;
    wire       ID_is_fence;
    wire [1:0] ID_system_op;
    wire       ID_is_muldiv;
    wire [2:0] ID_muldiv_op;

    wire [31:0] ID_imm;
    wire [31:0] ID_rs1data;
    wire [31:0] ID_rs2data;

    assign ID_rs1 = ID_instr[19:15];
    assign ID_rs2 = ID_instr[24:20];
    assign ID_rd  = ID_instr[11:7];

    cpu_decode u_cpu_decode (
        .instr     (ID_instr),

        .ExtOP     (ID_ExtOP),
        .RegWr     (ID_RegWr),
        .ALUAsrc   (ID_ALUAsrc),
        .ALUBsrc   (ID_ALUBsrc),
        .ALUctr    (ID_ALUctr),
        .Branch    (ID_Branch),

        .MemtoReg  (ID_MemtoReg),
        .MemWr     (ID_MemWr),
        .MemOP     (ID_MemOP),

        .use_rs1   (ID_use_rs1),
        .use_rs2   (ID_use_rs2),

        .illegal   (ID_illegal),
        .is_fence  (ID_is_fence),
        .system_op (ID_system_op),
        .is_muldiv (ID_is_muldiv),
        .muldiv_op (ID_muldiv_op)
    );

    imm_gen u_imm_gen (
        .instr (ID_instr),
        .ExtOP (ID_ExtOP),
        .imm   (ID_imm)
    );

    // FENCE 的顺序由阻塞式 MEM 级保证。
    // 它没有寄存器写回或数据访问副作用，
    // 因而不需要额外携带到后续流水级的控制位。

    // ========================================================
    // ID：错误信息生成
    // 错误随指令向后传递，不在 ID 立即停止老指令。
    // ========================================================

    reg [3:0]  ID_fault;
    reg [31:0] ID_fault_value;

    always @(*) begin
        ID_fault       = FAULT_NONE;
        ID_fault_value = 32'd0;

        if (ID_fetch_error) begin
            if (ID_fetch_fault == 2'b01)
                ID_fault = FAULT_IF_ALIGN;
            else
                ID_fault = FAULT_IF_BUS;

            ID_fault_value = ID_pc;
        end
        else if (ID_illegal) begin
            ID_fault       = FAULT_ILLEGAL;
            ID_fault_value = ID_instr;
        end
        else if (ID_system_op == 2'b01) begin
            ID_fault       = FAULT_ECALL;
            ID_fault_value = ID_instr;
        end
        else if (ID_system_op == 2'b10) begin
            ID_fault       = FAULT_EBREAK;
            ID_fault_value = ID_instr;
        end
    end

    // ========================================================
    // WB：写回寄存器及寄存器堆
    // ========================================================

    reg        WB_valid;
    reg        WB_RegWr;
    reg [4:0]  WB_rd;
    reg [31:0] WB_data;
    reg [31:0] WB_pc;
    reg [31:0] WB_instr;

    wire WB_write_enable;

    assign WB_write_enable =
        !reset && !halted && WB_valid && WB_RegWr;

    regfile u_regfile (
        .clock (clk),
        .reset (reset),

        .RegWr (WB_write_enable),
        .Ra    (ID_rs1),
        .Rb    (ID_rs2),
        .Rw    (WB_rd),
        .busW  (WB_data),

        .busA  (ID_rs1data),
        .busB  (ID_rs2data)
    );

    assign commit_valid = !reset && !halted && WB_valid;
    assign commit_pc    = WB_pc;
    assign commit_instr = WB_instr;

    // ========================================================
    // ID/EX 寄存器
    // ========================================================

    reg        EX_valid;
    reg [31:0] EX_pc;
    reg [31:0] EX_instr;
    reg [31:0] EX_imm;

    reg [4:0]  EX_rs1;
    reg [4:0]  EX_rs2;
    reg [4:0]  EX_rd;

    reg [31:0] EX_rs1data;
    reg [31:0] EX_rs2data;

    reg        EX_use_rs1;
    reg        EX_use_rs2;

    reg        EX_RegWr;
    reg        EX_ALUAsrc;
    reg [1:0]  EX_ALUBsrc;
    reg [3:0]  EX_ALUctr;
    reg [2:0]  EX_Branch;

    reg        EX_MemtoReg;
    reg        EX_MemWr;
    reg [2:0]  EX_MemOP;

    reg        EX_is_muldiv;
    reg [2:0]  EX_muldiv_op;
    reg        EX_muldiv_started; // 当前 EX 运算已交给执行单元

    reg [3:0]  EX_fault;
    reg [31:0] EX_fault_value;

    // ========================================================
    // EX/MEM 寄存器
    // ========================================================

    reg        MEM_valid;
    reg [31:0] MEM_pc;
    reg [31:0] MEM_instr;

    reg [31:0] MEM_result;        // ALU/乘除法结果或原始访存地址
    reg [31:0] MEM_store_data;    // store 的原始 rs2 数据

    reg [4:0]  MEM_rd;
    reg        MEM_RegWr;
    reg        MEM_MemtoReg;
    reg        MEM_MemWr;
    reg [2:0]  MEM_MemOP;

    reg [3:0]  MEM_fault;
    reg [31:0] MEM_fault_value;

    reg        MEM_lsu_started;  // 当前 MEM 访存已交给 LSU

    wire MEM_is_memory;

    assign MEM_is_memory = MEM_MemtoReg || MEM_MemWr;

    // ========================================================
    // MEM：访存单元
    // ========================================================

    wire        lsu_op_valid;
    wire        lsu_op_ready;

    wire        lsu_result_valid;
    wire        lsu_result_ready;
    wire [31:0] lsu_result_data;
    wire        lsu_result_error;
    wire [1:0]  lsu_result_fault;

    assign lsu_op_valid =
        !reset &&
        !halted &&
        MEM_valid &&
        MEM_is_memory &&
        (MEM_fault == FAULT_NONE) &&
        !MEM_lsu_started;

    assign lsu_result_ready =
        !reset &&
        !halted &&
        MEM_valid &&
        MEM_is_memory &&
        MEM_lsu_started &&
        (MEM_fault == FAULT_NONE);

    cpu_lsu u_cpu_lsu (
        .clk            (clk),
        .reset          (reset),

        .op_valid       (lsu_op_valid),
        .op_ready       (lsu_op_ready),
        .op_write       (MEM_MemWr),
        .op_addr        (MEM_result),
        .op_wdata       (MEM_store_data),
        .op_memop       (MEM_MemOP),

        .result_valid   (lsu_result_valid),
        .result_ready   (lsu_result_ready),
        .result_rdata   (lsu_result_data),
        .result_error   (lsu_result_error),
        .result_fault   (lsu_result_fault),

        .bus_req_valid  (data_req_valid),
        .bus_req_ready  (data_req_ready),
        .bus_req_addr   (data_req_addr),
        .bus_req_write  (data_req_write),
        .bus_req_wdata  (data_req_wdata),
        .bus_req_wstrb  (data_req_wstrb),

        .bus_rsp_valid  (data_rsp_valid),
        .bus_rsp_ready  (data_rsp_ready),
        .bus_rsp_rdata  (data_rsp_rdata),
        .bus_rsp_error  (data_rsp_error)
    );

    // ========================================================
    // MEM 完成判断及最终错误分类
    // ========================================================

    wire MEM_complete;

    reg [3:0]  MEM_final_fault;
    reg [31:0] MEM_final_fault_value;

    assign MEM_complete =
        MEM_valid &&
        (
            (MEM_fault != FAULT_NONE) ||
            !MEM_is_memory ||
            (MEM_lsu_started && lsu_result_valid)
        );

    always @(*) begin
        MEM_final_fault       = MEM_fault;
        MEM_final_fault_value = MEM_fault_value;

        if ((MEM_fault == FAULT_NONE) &&
            MEM_is_memory &&
            MEM_lsu_started &&
            lsu_result_error) begin

            MEM_final_fault_value = MEM_result;

            case (lsu_result_fault)
                2'b01: begin
                    if (MEM_MemWr)
                        MEM_final_fault = FAULT_STORE_ALIGN;
                    else
                        MEM_final_fault = FAULT_LOAD_ALIGN;
                end

                2'b10:
                    MEM_final_fault = FAULT_MEM_TYPE;

                default:
                    MEM_final_fault = FAULT_DATA_BUS;
            endcase
        end
    end

    assign mem_fire =
        !reset && !halted && MEM_complete;

    assign mem_fault_event =
        mem_fire && (MEM_final_fault != FAULT_NONE);

    assign mem_ready =
        !MEM_valid || mem_fire;

    // ========================================================
    // EX：数据前转
    // MEM 的结果比 WB 更新，具有更高优先级。
    // ========================================================

    wire        MEM_forward_valid;
    wire [31:0] MEM_forward_data;

    wire MEM_match_rs1;
    wire MEM_match_rs2;
    wire WB_match_rs1;
    wire WB_match_rs2;

    wire [31:0] EX_src1;
    wire [31:0] EX_src2;

    wire EX_dependency_wait;

    assign MEM_forward_valid =
        MEM_valid &&
        MEM_RegWr &&
        (MEM_rd != 5'd0) &&
        (MEM_fault == FAULT_NONE) &&
        (
            !MEM_MemtoReg ||
            (MEM_lsu_started &&
             lsu_result_valid &&
             !lsu_result_error)
        );

    assign MEM_forward_data =
        MEM_MemtoReg ? lsu_result_data : MEM_result;

    assign MEM_match_rs1 =
        EX_use_rs1 &&
        MEM_valid &&
        MEM_RegWr &&
        (MEM_rd != 5'd0) &&
        (MEM_rd == EX_rs1);

    assign MEM_match_rs2 =
        EX_use_rs2 &&
        MEM_valid &&
        MEM_RegWr &&
        (MEM_rd != 5'd0) &&
        (MEM_rd == EX_rs2);

    assign WB_match_rs1 =
        EX_use_rs1 &&
        WB_valid &&
        WB_RegWr &&
        (WB_rd != 5'd0) &&
        (WB_rd == EX_rs1);

    assign WB_match_rs2 =
        EX_use_rs2 &&
        WB_valid &&
        WB_RegWr &&
        (WB_rd != 5'd0) &&
        (WB_rd == EX_rs2);

    assign EX_src1 =
        (MEM_match_rs1 && MEM_forward_valid)
        ? MEM_forward_data
        : (WB_match_rs1 ? WB_data : EX_rs1data);

    assign EX_src2 =
        (MEM_match_rs2 && MEM_forward_valid)
        ? MEM_forward_data
        : (WB_match_rs2 ? WB_data : EX_rs2data);

    // 如果最新生产者在 MEM，但结果还不能前转，
    // 不能使用旧值让依赖者继续执行。
    assign EX_dependency_wait =
        (MEM_match_rs1 || MEM_match_rs2) &&
        !MEM_forward_valid;

    // ========================================================
    // EX：ALU 操作数及运算
    // ========================================================

    wire [31:0] EX_alu_A;
    reg  [31:0] EX_alu_B;

    wire [31:0] EX_alu_result;
    wire        EX_zero;
    wire        EX_less;

    assign EX_alu_A = EX_ALUAsrc ? EX_pc : EX_src1;

    always @(*) begin
        case (EX_ALUBsrc)
            2'b00:   EX_alu_B = EX_src2;
            2'b01:   EX_alu_B = EX_imm;
            2'b10:   EX_alu_B = 32'd4;
            default: EX_alu_B = 32'd0;
        endcase
    end

    alu u_alu (
        .A      (EX_alu_A),
        .B      (EX_alu_B),
        .ALUctr (EX_ALUctr),

        .Result (EX_alu_result),
        .Zero   (EX_zero),
        .Less   (EX_less)
    );

    // ========================================================
    // EX：多周期乘除法
    // 数据相关解决后接收操作数；开始后不重复发出请求。
    // 结果在进入 MEM 时消费，MEM 阻塞时由单元保持结果。
    // ========================================================

    wire        muldiv_op_valid;
    wire        muldiv_op_ready;
    wire        muldiv_result_valid;
    wire        muldiv_result_ready;
    wire [31:0] muldiv_result_data;
    wire        muldiv_result_error;
    wire        EX_execution_complete;
    wire [31:0] EX_execution_result;

    assign muldiv_op_valid =
        !reset && !halted && !mem_fault_event &&
        EX_valid && EX_is_muldiv &&
        (EX_fault == FAULT_NONE) &&
        !EX_dependency_wait && !EX_muldiv_started;

    assign muldiv_result_ready =
        ex_fire && EX_is_muldiv && EX_muldiv_started &&
        (EX_fault == FAULT_NONE);

    assign EX_execution_complete =
        (EX_fault != FAULT_NONE) || !EX_is_muldiv ||
        (EX_muldiv_started && muldiv_result_valid);

    assign EX_execution_result =
        EX_is_muldiv ? muldiv_result_data : EX_alu_result;

    muldiv_unit u_muldiv_unit (
        .clk          (clk),
        .reset        (reset),
        .flush        (halted || mem_fault_event),

        .op_valid     (muldiv_op_valid),
        .op_ready     (muldiv_op_ready),
        .op_a         (EX_src1),
        .op_b         (EX_src2),
        .op_funct3    (EX_muldiv_op),

        .result_valid (muldiv_result_valid),
        .result_ready (muldiv_result_ready),
        .result_data  (muldiv_result_data),
        .result_error (muldiv_result_error)
    );

    // ========================================================
    // EX：分支判断和目标地址
    // ========================================================

    reg EX_take_branch;

    wire [31:0] EX_branch_base;
    wire [31:0] EX_branch_sum;
    wire [31:0] EX_branch_target;
    wire        EX_branch_misaligned;

    reg [3:0]  EX_final_fault;
    reg [31:0] EX_final_fault_value;

    always @(*) begin
        EX_take_branch = 1'b0;

        case (EX_Branch)
            3'b001: EX_take_branch = 1'b1;      // JAL
            3'b010: EX_take_branch = 1'b1;      // JALR
            3'b100: EX_take_branch = EX_zero;   // BEQ
            3'b101: EX_take_branch = !EX_zero;  // BNE
            3'b110: EX_take_branch = EX_less;   // BLT / BLTU
            3'b111: EX_take_branch = !EX_less;  // BGE / BGEU
            default: EX_take_branch = 1'b0;
        endcase
    end

    assign EX_branch_base =
        (EX_Branch == 3'b010) ? EX_src1 : EX_pc;

    assign EX_branch_sum = EX_branch_base + EX_imm;

    // JALR 清除目标地址最低位。
    // 不支持压缩指令，因此清除后仍需检查 bit1。
    assign EX_branch_target =
        (EX_Branch == 3'b010)
        ? {EX_branch_sum[31:1], 1'b0}
        : EX_branch_sum;

    assign EX_branch_misaligned =
        EX_take_branch &&
        (EX_branch_target[1:0] != 2'b00);

    always @(*) begin
        EX_final_fault       = EX_fault;
        EX_final_fault_value = EX_fault_value;

        // 正常 M 编码不会产生 result_error；防御性保留非法诊断。
        if ((EX_fault == FAULT_NONE) && EX_is_muldiv &&
            EX_muldiv_started && muldiv_result_valid &&
            muldiv_result_error) begin
            EX_final_fault       = FAULT_ILLEGAL;
            EX_final_fault_value = EX_instr;
        end
        else if ((EX_fault == FAULT_NONE) && EX_branch_misaligned) begin
            EX_final_fault       = FAULT_JUMP_ALIGN;
            EX_final_fault_value = EX_branch_target;
        end
    end

    // ========================================================
    // EX、ID 级握手与跳转确认
    // ========================================================

    assign ex_fire =
        !reset &&
        !halted &&
        !mem_fault_event &&
        EX_valid &&
        mem_ready &&
        !EX_dependency_wait &&
        EX_execution_complete;

    assign ex_ready = !EX_valid || ex_fire;

    wire EX_fence_i=EX_instr[6:0]==7'b0001111 && EX_instr[14:12]==3'b001;
    assign redirect_valid =
        ex_fire &&
        (EX_take_branch || EX_fence_i) &&
        (EX_final_fault == FAULT_NONE);

    assign icache_invalidate=ex_fire && EX_fence_i && EX_final_fault==FAULT_NONE;
    assign redirect_pc = EX_fence_i ? EX_pc+32'd4 : EX_branch_target;

    assign id_fire =
        !reset &&
        !halted &&
        !mem_fault_event &&
        !redirect_valid &&
        ID_valid &&
        ex_ready;

    // ========================================================
    // ID/EX 更新及阻塞时的前转值保存
    // ========================================================

    always @(posedge clk) begin
        if (reset) begin
            EX_valid       <= 1'b0;
            EX_pc          <= 32'd0;
            EX_instr       <= 32'h0000_0013;
            EX_imm         <= 32'd0;

            EX_rs1         <= 5'd0;
            EX_rs2         <= 5'd0;
            EX_rd          <= 5'd0;
            EX_rs1data     <= 32'd0;
            EX_rs2data     <= 32'd0;

            EX_use_rs1     <= 1'b0;
            EX_use_rs2     <= 1'b0;

            EX_RegWr       <= 1'b0;
            EX_ALUAsrc     <= 1'b0;
            EX_ALUBsrc     <= 2'd0;
            EX_ALUctr      <= 4'd0;
            EX_Branch      <= 3'd0;

            EX_MemtoReg    <= 1'b0;
            EX_MemWr       <= 1'b0;
            EX_MemOP       <= 3'd0;
            EX_is_muldiv   <= 1'b0;
            EX_muldiv_op   <= 3'd0;

            EX_fault       <= FAULT_NONE;
            EX_fault_value <= 32'd0;
        end
        else if (halted || mem_fault_event || redirect_valid) begin
            EX_valid <= 1'b0;
        end
        else if (ex_ready) begin
            EX_valid <= id_fire;

            if (id_fire) begin
                EX_pc          <= ID_pc;
                EX_instr       <= ID_instr;
                EX_imm         <= ID_imm;

                EX_rs1         <= ID_rs1;
                EX_rs2         <= ID_rs2;
                EX_rd          <= ID_rd;
                EX_rs1data     <= ID_rs1data;
                EX_rs2data     <= ID_rs2data;

                EX_use_rs1     <= ID_use_rs1;
                EX_use_rs2     <= ID_use_rs2;

                EX_RegWr       <= ID_RegWr;
                EX_ALUAsrc     <= ID_ALUAsrc;
                EX_ALUBsrc     <= ID_ALUBsrc;
                EX_ALUctr      <= ID_ALUctr;
                EX_Branch      <= ID_Branch;

                EX_MemtoReg    <= ID_MemtoReg;
                EX_MemWr       <= ID_MemWr;
                EX_MemOP       <= ID_MemOP;
                EX_is_muldiv   <= ID_is_muldiv;
                EX_muldiv_op   <= ID_muldiv_op;

                EX_fault       <= ID_fault;
                EX_fault_value <= ID_fault_value;
            end
        end
        else begin
            // EX 等待时，WB 可能先完成并离开。
            // 保存获得的最新值，避免之后退回旧操作数。
            if (WB_match_rs1)
                EX_rs1data <= WB_data;

            if (WB_match_rs2)
                EX_rs2data <= WB_data;

            // MEM 比 WB 新，放在后面以保持最高优先级。
            if (MEM_match_rs1 && MEM_forward_valid)
                EX_rs1data <= MEM_forward_data;

            if (MEM_match_rs2 && MEM_forward_valid)
                EX_rs2data <= MEM_forward_data;
        end
    end

    // ========================================================
    // 当前 EX 指令的乘除法启动标志
    // 指令离开或被清除时复位，新指令不得继承上一笔状态。
    // ========================================================

    always @(posedge clk) begin
        if (reset || halted || mem_fault_event || redirect_valid)
            EX_muldiv_started <= 1'b0;
        else if (ex_ready)
            EX_muldiv_started <= 1'b0;
        else if (muldiv_op_valid && muldiv_op_ready)
            EX_muldiv_started <= 1'b1;
    end

    // ========================================================
    // EX/MEM 更新
    // MEM 被访存阻塞时保持全部指令信息。
    // ========================================================

    always @(posedge clk) begin
        if (reset) begin
            MEM_valid       <= 1'b0;
            MEM_pc          <= 32'd0;
            MEM_instr       <= 32'h0000_0013;

            MEM_result      <= 32'd0;
            MEM_store_data  <= 32'd0;

            MEM_rd          <= 5'd0;
            MEM_RegWr       <= 1'b0;
            MEM_MemtoReg    <= 1'b0;
            MEM_MemWr       <= 1'b0;
            MEM_MemOP       <= 3'd0;

            MEM_fault       <= FAULT_NONE;
            MEM_fault_value <= 32'd0;
            MEM_lsu_started <= 1'b0;
        end
        else if (halted || mem_fault_event) begin
            MEM_valid       <= 1'b0;
            MEM_lsu_started <= 1'b0;
        end
        else if (mem_ready) begin
            MEM_valid       <= ex_fire;
            MEM_lsu_started <= 1'b0;

            if (ex_fire) begin
                MEM_pc          <= EX_pc;
                MEM_instr       <= EX_instr;

                MEM_result      <= EX_execution_result;
                MEM_store_data  <= EX_src2;

                MEM_rd          <= EX_rd;
                MEM_RegWr       <= EX_RegWr;
                MEM_MemtoReg    <= EX_MemtoReg;
                MEM_MemWr       <= EX_MemWr;
                MEM_MemOP       <= EX_MemOP;

                MEM_fault       <= EX_final_fault;
                MEM_fault_value <= EX_final_fault_value;
            end
        end
        else if (lsu_op_valid && lsu_op_ready) begin
            // 当前访问只交给 LSU 一次。
            MEM_lsu_started <= 1'b1;
        end
    end

    // ========================================================
    // MEM/WB 更新
    // WB 没有外部背压，每条有效指令仅停留一个周期。
    // 出错指令不进入有效 WB。
    // ========================================================

    always @(posedge clk) begin
        if (reset) begin
            WB_valid <= 1'b0;
            WB_RegWr <= 1'b0;
            WB_rd    <= 5'd0;
            WB_data  <= 32'd0;
            WB_pc    <= 32'd0;
            WB_instr <= 32'h0000_0013;
        end
        else begin
            WB_valid <= mem_fire && !mem_fault_event;

            if (mem_fire && !mem_fault_event) begin
                WB_RegWr <= MEM_RegWr;
                WB_rd    <= MEM_rd;
                WB_pc    <= MEM_pc;
                WB_instr <= MEM_instr;

                if (MEM_MemtoReg)
                    WB_data <= lsu_result_data;
                else
                    WB_data <= MEM_result;
            end
        end
    end

    // ========================================================
    // 精确停止及错误信息保存
    // 保存出错指令信息，直到系统复位。
    // ========================================================

    always @(posedge clk) begin
        if (reset) begin
            halted      <= 1'b0;
            fault_cause <= FAULT_NONE;
            fault_pc    <= 32'd0;
            fault_value <= 32'd0;
        end
        else if (mem_fault_event) begin
            halted      <= 1'b1;
            fault_cause <= MEM_final_fault;
            fault_pc    <= MEM_pc;
            fault_value <= MEM_final_fault_value;
        end
    end

    always @(posedge clk) begin
        if(reset) begin
            perf_cycles<=0;perf_retired<=0;perf_mem_wait<=0;
            perf_mul_wait<=0;perf_redirects<=0;perf_pc<=0;
        end else if(!halted) begin
            perf_cycles<=perf_cycles+1'b1;
            if(commit_valid) begin perf_retired<=perf_retired+1'b1;perf_pc<=commit_pc;end
            if(MEM_valid && MEM_is_memory && !MEM_complete) perf_mem_wait<=perf_mem_wait+1'b1;
            if(EX_valid && EX_is_muldiv && !(EX_muldiv_started && muldiv_result_valid))
                perf_mul_wait<=perf_mul_wait+1'b1;
            if(redirect_valid) perf_redirects<=perf_redirects+1'b1;
        end
    end
endmodule