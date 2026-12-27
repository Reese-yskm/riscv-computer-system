// 硬件模块 | soc_defs.vh | 定义总线地址与外设常量
`ifndef SOC_DEFS_VH
`define SOC_DEFS_VH

// ============================================================
// 系统基本参数
// ============================================================

`define SOC_ADDR_WIDTH       32             // CPU 地址位宽
`define SOC_DATA_WIDTH       32             // CPU 数据位宽
`define SOC_STRB_WIDTH       4              // 每个写使能位对应一个字节

`define SOC_BOARD_CLK_HZ     100_000_000    // 板载输入时钟：100 MHz
`define SOC_SYS_CLK_HZ       50_000_000     // 系统目标时钟：50 MHz，需实现时序验收
`define SOC_PIXEL_CLK_HZ     25_000_000     // VGA 像素推进率：25 MHz，不是独立时钟

`define SOC_RESET_PC         32'h0000_0000 // CPU 复位后的取指地址

// ============================================================
// 程序存储器
// 保存程序指令及启动时需要复制的只读初始化镜像。
// CPU 取指接口、数据读取接口均可访问，普通软件不可写入。
// 仅 CPU 保持复位的独立 UART 加载模式允许写入程序区。
// ============================================================

`define SOC_IMEM_BASE        32'h0000_0000 // 程序存储器起始地址
`define SOC_IMEM_BYTES       32'h0001_0000 // 程序存储器容量：64 KiB
`define SOC_IMEM_WORDS       16_384        // 32 位存储单元数量

// ============================================================
// 数据存储器
// 保存运行时数据、BSS、栈等。
// STACK_TOP 是存储区末尾的后一字节地址。
// 栈向低地址增长，启动代码将 SP 设置为此地址。
// ============================================================

`define SOC_DMEM_BASE        32'h0010_0000 // 数据存储器起始地址
`define SOC_DMEM_BYTES       32'h0002_0000 // 数据存储器容量：128 KiB
`define SOC_DMEM_WORDS       32_768        // 32 位存储单元数量
`define SOC_STACK_TOP        32'h0012_0000 // 初始栈顶，满足 16 字节对齐

// ============================================================
// 字符显存
// 每个字符保存 ASCII 码，相同索引另有一个颜色属性字节。
// 属性高四位为背景，低四位为前景；默认 0x07，黑底白字。
// 共缓存 64 行，每行地址跨度为 128 字节。
// 每行前 70 字节用于字符，其余字节保留。
// ============================================================

`define SOC_VRAM_BASE        32'h0020_0000 // 字符显存起始地址
`define SOC_VRAM_BYTES       32'h0000_4000 // 字符及属性窗口：16 KiB
`define SOC_TEXT_PLANE_BYTES 32'h0000_2000 // 每平面 8192 个单字节单元
`define SOC_ATTR_BASE        32'h0020_2000 // 颜色属性起始地址

`define SOC_TEXT_COLS        70            // 屏幕可见字符列数
`define SOC_TEXT_ROWS        30            // 屏幕可见字符行数
`define SOC_TEXT_BUF_ROWS    64            // 显存缓存的物理行数
`define SOC_TEXT_ROW_STRIDE  128           // 每个物理行占用的字节数

`define SOC_GLYPH_WIDTH      9             // 每个字符格的宽度
`define SOC_GLYPH_HEIGHT     16            // 每个字符格的高度

// ============================================================
// 字模存储器
// 地址由 {ASCII[7:0], 字模行号[3:0]} 组成。
// 每个存储单元保存一行字模，低 9 位有效。
// ============================================================

`define SOC_FONT_ADDR_WIDTH 12            // 字模地址位宽
`define SOC_FONT_DATA_WIDTH 12            // 每行字模的存储位宽
`define SOC_FONT_WORDS      4096          // 256 个字符，每个字符 16 行

// ============================================================
// 显示控制寄存器
// 以下 OFFSET 均为相对于 SOC_DISPLAY_BASE 的字节偏移。
// 控制寄存器采用对齐的 32 位读写。
// ============================================================

`define SOC_DISPLAY_BASE    32'h0021_0000 // 显示控制区域起始地址
`define SOC_DISPLAY_BYTES   32'h0000_1000 // 显示控制区域大小：4 KiB

`define DISP_TOP_ROW_OFFSET 32'h0000_0000 // 起始物理行，低 6 位有效
`define DISP_CURSOR_ROW_OFFSET \
                                   32'h0000_0004 // 光标屏幕行
`define DISP_CURSOR_COL_OFFSET \
                                   32'h0000_0008 // 光标列
`define DISP_CURSOR_CTRL_OFFSET \
                                   32'h0000_000C // 光标控制

`define DISP_CURSOR_ENABLE_BIT 0           // 光标控制 bit0：显示光标
`define DISP_CURSOR_BLINK_BIT  1           // 光标控制 bit1：允许闪烁

// ============================================================
// 键盘外设
// 缓冲原始 PS/2 扫描码字节，由软件处理前缀和字符映射。
// 32 个槽位保留一个空槽，有效容量为 31 个扫描码字节。
// 每个槽位占 4 字节，低 8 位保存扫描码。
// ============================================================

`define SOC_KEYBOARD_BASE   32'h0030_0000 // 键盘区域起始地址
`define SOC_KEYBOARD_BYTES  32'h0000_1000 // 键盘区域大小：4 KiB

`define KBD_FIFO_DEPTH      32            // 循环缓冲区槽位数量
`define KBD_PTR_WIDTH       5             // head、tail 指针位宽

`define KBD_HEAD_OFFSET     32'h0000_0000 // CPU 更新，硬件读取
`define KBD_TAIL_OFFSET     32'h0000_0004 // 硬件更新，CPU 读取
`define KBD_OVERFLOW_OFFSET 32'h0000_0008 // 溢出标志，写 1 清除
`define KBD_STATUS_OFFSET   32'h0000_000C // 键盘缓冲区状态，只读
`define KBD_BUFFER_OFFSET   32'h0000_0100 // 第 0 个扫描码槽位

`define KBD_STATUS_EMPTY_BIT 0             // 状态 bit0：缓冲区为空
`define KBD_STATUS_FULL_BIT  1             // 状态 bit1：缓冲区已满

// ============================================================
// 基础外设地址区域
// 寄存器的具体定义在对应模块实现时补充。
// ============================================================

`define SOC_GPIO_BASE       32'h0040_0000 // 开关和 LED 外设
`define SOC_GPIO_BYTES      32'h0000_1000 // GPIO 区域大小：4 KiB

`define SOC_TIMER_BASE      32'h0050_0000 // 64 位微秒计数器
`define SOC_TIMER_BYTES     32'h0000_1000 // 定时器区域大小：4 KiB

// ============================================================
// UART 外设
// 已实现双向收发、FIFO、错误状态，固定 115200、8O1。
// CPU 使用轮询访问，不提供中断或硬件流控。
// ============================================================

`define SOC_UART_BASE       32'h0060_0000 // UART 外设区域
`define SOC_UART_BYTES      32'h0000_1000 // UART 区域大小：4 KiB

`define SOC_UART_BAUD       115200        // 固定波特率
`define SOC_UART_LOAD_BAUD 921600 // 下载模式专用，普通终端仍为 115200
`define UART_TXDATA_OFFSET  32'h0000_0000 // 只写，低 8 位入队
`define UART_RXDATA_OFFSET  32'h0000_0004 // 只读并弹出，低 8 位有效
`define UART_STATUS_OFFSET  32'h0000_0008 // FIFO 与发送器状态
`define UART_ERRORS_OFFSET  32'h0000_000C // 错误标志，写 1 清除
`define UART_LEVELS_OFFSET  32'h0000_0010 // RX[6:0]、TX[14:8] 数量
`define UART_BAUD_OFFSET    32'h0000_0014 // 只读，返回波特率
`define UART_CRYPT_STATE_OFFSET 32'h0000_0020 // 读状态；写 1 从开关重载密钥
`define UART_CRYPT_DATA_OFFSET  32'h0000_0024 // 写字符并步进；读上次结果
`define UART_CRYPT_KEY_OFFSET   32'h0000_0028 // 只读，SW[7:0] 同步值
`define UART_CRYPT_COUNT_OFFSET 32'h0000_002C // 只读，处理字符数


// ============================================================
// 后续扩展地址区域
// Flash、DDR 尚未实现，访问时返回错误响应。
// ============================================================

`define SOC_FLASH_BASE      32'h3000_0000 // 预留 Flash 窗口
`define SOC_FLASH_BYTES     32'h0100_0000 // Flash 窗口大小：16 MiB

`define SOC_DDR_BASE        32'h8000_0000 // 已接入 MIG 的 DDR2 数据窗口
`define SOC_DDR_BYTES       32'h0800_0000 // DDR2 窗口大小：128 MiB

// ============================================================
// 像素图形：独立于字符/属性显存，640×480、16 色可编程调色板。
// CPU 每字节访问一个像素，只有低四位有效；物理存储约 150 KiB。
`define SOC_GPU_BASE       32'h0070_0000
`define SOC_GPU_BYTES      32'h0000_1000
`define SOC_GPU_FB_BASE    32'h0080_0000
`define SOC_GPU_FB_BYTES   32'h0004_B000
// ============================================================

// ============================================================
// 进阶 AXI/DDR：保留 BRAM 启动，同时支持 DDR 取指和数据访问。
// DDR 取指和 I/D Cache 已接入；CSR、中断和 Flash 启动尚未实现。
// ============================================================
`define SOC_DDR_VIDEO_BASE   32'h0090_0000
`define SOC_DDR_VIDEO_BYTES  32'h0000_1000
`define SOC_DDR_UNCACHED_BASE 32'h8700_0000 // 显存及共享缓冲，不建立地址别名
`define SOC_CACHE_CTRL_BASE 32'h00A0_0000 // Cache 使能、失效和命中统计

`endif
