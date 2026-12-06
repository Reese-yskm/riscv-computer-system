# RV32I SoC 裸机终端

本项目是在 Nexys A7 上运行的 RV32I 裸机软件。启动后通过 VGA 显示 `RV32I MyOS` 和 `MyOS >`。键盘输入会回显，支持回车、退格和滚屏。

| 命令         | 行为                                                         |
| ------------ | ------------------------------------------------------------ |
| `hello`      | 显示 `Hello World!`                                          |
| `time`       | 显示硬件定时器的微秒计数低 32 位，约每 71 分 35 秒回绕       |
| `fib N`      | 计算第 N 个斐波那契数，N 为 0 到 46。例如 `fib 10` 输出 `55` |
| 其他非空命令 | 显示 `Unknown Command`                                       |

## 交叉编译

在 Linux 或 WSL 中进入本目录。需要 GNU Make、Python 3 和 RISC-V GNU 交叉工具链。Makefile 默认调用 `riscv64-linux-gnu-gcc`、`riscv64-linux-gnu-objdump` 和 `riscv64-linux-gnu-readelf`。

```bash
make check
make
riscv64-linux-gnu-readelf -h build/main.elf
```

编译器必须支持 `-march=rv32i -mabi=ilp32`。检查 ELF 文件头，确认它是小端 RISC-V ELF32 可执行文件，入口地址为 `0x0`。如果工具链使用其他前缀，在构建时指定 `RISCV_PREFIX`，例如 `make RISCV_PREFIX=riscv64-unknown-elf-`。

| 产物                                      | 用途                                                |
| ----------------------------------------- | --------------------------------------------------- |
| `build/main.elf`                          | 链接后的裸机程序                                    |
| `build/main.dump`、`build/main.map`       | 反汇编和链接地址，用于排查启动及内存问题            |
| `build/instruction.mem`                   | 指令存储器镜像，16,384 个 32 位字，空余部分填充 NOP |
| `build/data.mem`                          | 数据存储器镜像，32,768 个 32 位字，空余部分填零     |
| `build/instruction.coe`、`build/data.coe` | 供 Block Memory Generator IP 使用的可选镜像         |

## 在 Vivado 中加载并上板

1. 将**同一次构建**的两份 `.mem` 文件复制到 Vivado 工程的 `system.srcs/sources_1/imports/`，确认它们已加入 **Design Sources**。
2. 检查 `system_top.v` 的 `PROGRAM_INIT_FILE` 为 `"instruction.mem"`。如果工程中的 `data_mem.v` 使用 `"terminal_data.mem"`，将生成的 `build/data.mem` 复制为 `imports/terminal_data.mem`。数据镜像的文件名要与 `INIT_FILE` 一致。
3. 更新镜像后重跑综合。检查综合日志是否报告两份预期的 `.mem` 文件均被 `$readmemh` 成功读取，再完成实现、生成并烧录新 `.bit`。
4. 上板后先确认 VGA 显示开机标题和提示符，再输入 `hello`、`time` 和 `fib 10`。

当前 RTL 使用推断的 BRAM，通过 `$readmemh` 读取 `.mem`。

## 内存和外设接口

| 内容               | 地址或约定                                                          |
| ------------------ | ------------------------------------------------------------------- |
| 指令存储器（IMEM） | 64 KiB，从 `0x00000000` 开始，存放 `.text`                          |
| 数据存储器（DMEM） | 128 KiB，从 `0x00100000` 开始，存放 `.rodata`、`.data`、`.bss` 和栈 |
| 栈                 | 栈顶为 `0x00120000`，预留 4 KiB                                     |
| VGA 字符显存       | 按字节寻址，每行跨度 128 字节，可见区域为 70 列 × 30 行             |
| 键盘               | PS/2 Scan Code Set 2，由软件将扫描码转换为字符                      |
| 定时器             | 在 `TIMER_BASE + 0x00` 读取微秒计数低 32 位                         |

`startup.S` 设置栈并清零 BSS，然后调用 `main()`。`sections.ld` 定义链接地址。`sys.h` 中的外设地址及寄存器偏移应与硬件的 `soc_defs.vh` 一致。
