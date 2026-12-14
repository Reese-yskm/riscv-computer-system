`include "soc_defs.vh"

// ============================================================
// 系统时钟与复位管理
//
// 时钟结构：
// The 100 MHz board clock feeds an MMCM that generates the 50 MHz sys_clk.
// CPU、外设和旧字符显示使用 sys_clk；DDR VGA 使用独立的 40 MHz 时钟。
//
// 依赖 IP：
// The internal MMCM receives 100 MHz and produces a buffered 50 MHz clock.
// The lock output controls the system-reset synchronizer.
//
// 复位输入：
// reset_btn 为高电平按下的板载按钮。
// 按钮先同步，再进行 10 ms 稳定电平消抖。
// 按下、松开都需要连续稳定约 10 ms 才确认。
//
// 复位输出：
// sys_reset 为高电平有效。
// 时钟未锁定或按钮确认按下时，保持系统复位。
// 复位请求撤销后，经过两级寄存器同步释放。
//
// 启动行为：
// 上电先保持复位。
// 时钟锁定后，等待按钮输入稳定。
// 按钮未按下且消抖完成后，释放系统复位。
//
// 时钟 IP 的 reset 固定为 0。
// 按钮不重启时钟 IP，避免复位系统时停止系统时钟。
//
// 本模块只产生系统复位信号。
// 清屏、恢复全局变量、清零 BSS 等由启动软件完成。
// ============================================================

module clock_reset (
    input  wire CLK100MHZ,        // 板载 100 MHz 时钟
    input  wire reset_btn,        // 高电平按下的复位按钮

    output wire sys_clk,          // 统一的 50 MHz 系统时钟
    output wire sys_reset,        // 高电平有效的系统复位
    output wire clock_locked      // 时钟 IP 已锁定，可用于调试
);

    // ========================================================
    // 时钟 IP
    // ========================================================

    // 输入缓冲由 system_top 统一提供，时钟 IP 使用 No_buffer。
    // 100 MHz input, 1000 MHz VCO, 50 MHz system output.
    // Keep this clock independent of cached Clocking Wizard products.
    wire sys_clock_raw, feedback_raw, feedback;
    MMCME2_BASE #(
        .CLKIN1_PERIOD(10.0), .DIVCLK_DIVIDE(1),
        .CLKFBOUT_MULT_F(10.0), .CLKOUT0_DIVIDE_F(20.0)
    ) u_system_clock (
        .CLKIN1(CLK100MHZ), .CLKFBIN(feedback), .CLKFBOUT(feedback_raw),
        .CLKOUT0(sys_clock_raw), .LOCKED(clock_locked),
        .RST(1'b0), .PWRDWN(1'b0)
    );
    BUFG u_system_feedback (.I(feedback_raw), .O(feedback));
    BUFG u_system_global (.I(sys_clock_raw), .O(sys_clk));

    // ========================================================
    // 时钟锁定状态转换为本时钟域的复位
    //
    // 失锁时异步置位。
    // 锁定后经过两个 sys_clk 上升沿同步释放。
    // ========================================================

    (* ASYNC_REG = "TRUE" *)
    reg [1:0] lock_reset_pipe = 2'b11;

    wire lock_reset;             // 时钟尚未稳定释放的内部复位

    always @(posedge sys_clk or negedge clock_locked) begin
        if (!clock_locked)
            lock_reset_pipe <= 2'b11;
        else
            lock_reset_pipe <= {lock_reset_pipe[0], 1'b0};
    end

    assign lock_reset = lock_reset_pipe[1];

    // ========================================================
    // 按钮同步与消抖
    // 50 MHz 下 500000 拍对应 10 ms。
    // ========================================================

    localparam integer DEBOUNCE_CYCLES =
        `SOC_SYS_CLK_HZ / 100;

    (* ASYNC_REG = "TRUE" *)
    reg [1:0] btn_sync = 2'b00;   // 按钮输入同步寄存器

    reg [31:0] debounce_count = 32'd0; // 新电平持续的周期数
    reg        button_reset = 1'b1;   // 已确认的按钮复位状态

    always @(posedge sys_clk) begin
        if (lock_reset) begin
            btn_sync       <= 2'b00;
            debounce_count <= 32'd0;
            button_reset   <= 1'b1;
        end
        else begin
            btn_sync <= {btn_sync[0], reset_btn};

            if (btn_sync[1] == button_reset) begin
                // 输入回到已确认状态，取消本次变化计时。
                debounce_count <= 32'd0;
            end
            else if (debounce_count == DEBOUNCE_CYCLES - 1) begin
                // 新电平连续稳定 10 ms，接受该状态。
                button_reset   <= btn_sync[1];
                debounce_count <= 32'd0;
            end
            else begin
                debounce_count <= debounce_count + 32'd1;
            end
        end
    end

    // ========================================================
    // 最终系统复位
    // 时钟不稳定或按钮确认按下，均要求保持复位。
    // 复位请求有效时异步置位，撤销后同步释放。
    // ========================================================

    wire reset_request;

    assign reset_request = lock_reset || button_reset;

    (* ASYNC_REG = "TRUE" *)
    reg [1:0] system_reset_pipe = 2'b11;

    always @(posedge sys_clk or posedge reset_request) begin
        if (reset_request)
            system_reset_pipe <= 2'b11;
        else
            system_reset_pipe <= {system_reset_pipe[0], 1'b0};
    end

    assign sys_reset = system_reset_pipe[1];

endmodule
