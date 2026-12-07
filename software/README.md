# RV32IM SoC 裸机终端

本项目是在 Nexys A7 上运行的 RV32IM 裸机软件。启动后显示 `RV32IM MyOS` 和 `MyOS >`，输出同时送到 VGA 与串口。SW15=0 选择键盘输入，SW15=1 选择串口输入；切换会丢弃未提交命令。支持回车、退格和滚屏。

| 命令         | 行为                                                         |
| ------------ | ------------------------------------------------------------ |
| `hello`      | 显示 `Hello World!`                                          |
| `time`       | 显示硬件定时器的微秒计数低 32 位，约每 71 分 35 秒回绕       |
| `fib N`      | 计算第 N 个斐波那契数，N 为 0 到 46。例如 `fib 10` 输出 `55` |
| `uart` | 显示串口配置和队列数量 |
| `crypt` | 进入教学 LFSR 加扰演示，需要 SW15=1 |
| 其他非空命令 | 显示 `Unknown Command`                                       |

## 交叉编译

在 Linux 或 WSL 中进入本目录。需要 GNU Make、Python 3 和 RISC-V GNU 交叉工具链。Makefile 默认调用 `riscv64-unknown-elf-gcc`、`riscv64-unknown-elf-objdump` 和 `riscv64-unknown-elf-readelf`。

```bash
make check
make
riscv64-unknown-elf-readelf -h build/main.elf
```

编译器必须支持 `-march=rv32im -mabi=ilp32`。检查 ELF 文件头，确认它是小端 RISC-V ELF32 可执行文件，入口地址为 `0x0`。如果工具链使用其他前缀，在构建时指定 `RISCV_PREFIX`，例如 `make RISCV_PREFIX=riscv64-unknown-elf-`。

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
5. 串口终端选择实际枚举出的 COM 口，设置 115200、8 数据位、奇校验、1 停止位、无流控，关闭本地回显。SW15 拨到 1 并等待新提示符后即可输入；拨回 0 切换到键盘。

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


## UART 扩展

串口为固定 115200、8O1 的轮询外设，RX/TX 各有 64 字节 FIFO。寄存器基址为 `0x00600000`，偏移为 TXDATA=0、RXDATA=4、STATUS=8、ERRORS=12、LEVELS=16、BAUD=20。读 RXDATA 弹出一次，写 TXDATA 排入一个字节；访问前需检查状态。错误位依次为奇校验、停止位、接收溢出、零密钥拒绝，写 1 清除。

- 键盘与串口共用命令处理，但只执行 SW15 当前选中的来源；另一路输入会排空并丢弃，不会缓存到以后执行。
- UART 输入接受 CR、LF、CRLF，CRLF 只提交一次；BS 和 DEL 均作为退格。输出换行转为 CRLF。
- 新增 `uart` 命令显示配置及当前队列数量；原 `hello`、`time`、`fib N` 保留。
- 接收错误时清除未完成命令并提示重输。无硬件流控，FIFO 容量有限；等待提示符再发送一条命令，不保证无限速粘贴或任意长二进制流不丢失。
- 加扰与独立程序加载现已加入，见下文。CPU 保持现场暂停/单步/断点、寄存器查看、中断、DMA 和动态波特率仍未实现。

新增和修改过的软件需配套本轮含 UART 的硬件，旧硬件访问该地址会报错。串口仍需开发者运行仿真与上板验收，编译完成不代表功能验证通过。


## LFSR 加密解密演示

先重新生成并烧录包含本轮硬件及软件镜像的 bitstream。电脑终端使用 115200、8O1、无流控，关闭本地回显；SW14=0 保持普通运行，SW15=1 选择串口命令输入。

1. SW[7:0] 设置非零密钥，例如 0xA5。发送 `crypt` 并等待三行帮助全部输出，再发送文本。
2. 输入限于 `?` 或 `@` 到 `~`，共 64 个字符；字母在此范围，空格和数字不在范围。CR/LF 原样转发且不消耗密钥序列。不支持任意二进制文件加密。
3. 程序每收到一个字符，由硬件产生 6 位序列，异或低六位，结果直接回串口并显示在 VGA。记录密文时只取帮助和结束提示之间的变换结果。
4. 停止输入，保持相同密钥，按住 BTNU 超过 10 ms 后松开。等待约 20 ms，重新发送刚才的密文，收到原文。也可退出后重新进入 `crypt`，进入时会重载密钥。
5. 使用电脑工具发送字节 0x1D（Ctrl+]）退出。终端若不支持该快捷键，可用十六进制发送；也可将 SW15 拨回 0。退出后返回普通提示符。

多项式为 x^8+x^6+x^5+x^4+1，左移反馈 state[7]^state[5]^state[4]^state[3]。每次先取 state[7]，依次用于字符 bit0 到 bit5，处理后推进六次。输入 `?` 先还原为 0x7F，输出 0x7F 则显示为 `?`。这是讲义式可逆加扰，不是现代安全加密。零密钥被拒绝，保留当前序列并置 ERRORS bit3。

| UART 偏移 | 名称 | 行为 |
| --- | --- | --- |
| 0x20 | CRYPT_STATE | 读当前 8 位状态；写完整字 1 从同步开关值重载 |
| 0x24 | CRYPT_DATA | 写合法字符步进一次；读最近结果；其他字符写入返回总线错误 |
| 0x28 | CRYPT_KEY | 只读，SW[7:0] 的同步值 |
| 0x2C | CRYPT_COUNT | 只读，自最近一次有效密钥重载起处理的字符数 |

按键与 MMIO 重载同效。按钮内部同步并消抖；若重载和数据写入同拍，先加载新密钥再处理字符。CR/LF 由软件跳过硬件变换。收发错误时结束演示，需重新从相同密钥开始；输入速度仍受有限 FIFO 限制。

## 通过串口替换程序和数据

本功能需要先烧录含 `uart_loader` 的新版硬件。此后同一硬件上的程序变化可以直接下载两份 RAM 镜像，无需每次重跑硬件综合。

- SW14 从 0 拨到 1，稳定约 10 ms 后进入独立加载模式，回复 `L` 加 LF。CPU 保持复位，普通 C 终端停止，UART 归硬件加载器独占。SW15 不影响加载器。
- 电脑先关闭占用 COM 口的串口终端，运行下面的脚本。脚本校验镜像格式及完整深度，然后写入 IMEM、逐字读回，再写入 DMEM、逐字读回；两份全部一致后才发送 `q` 运行。
- 下载完成后 CPU 从 PC=0 重新启动，SW14 拨回 0，为下次进入作准备。仅将 SW14 拨回 0 不会退出尚未完成的下载。
- 下载或校验失败时，脚本不继续发送运行命令；保持加载模式，排查后重新运行脚本，从 `r` 重新加载完整镜像。`r` 不清空 RAM，也不恢复原镜像。
- 不保存 CPU 现场，不支持保持现场的暂停/继续、单步、断点或寄存器读写。普通运行时仍禁止 CPU 写程序区。

Windows PowerShell，`COM5` 替换成设备管理器显示的实际端口：

```powershell
cd F:\DigitalDesign\riscv-computer-system\software
python -m pip install pyserial
python uart_load.py COM5
```

默认读取本目录 `build/instruction.mem`（16384 字）和 `build/data.mem`（32768 字），先在 WSL/Linux 执行 `make` 生成。也可显式指定仓库内配套的镜像：

```powershell
python uart_load.py COM5 --imem ../system/system.srcs/sources_1/imports/instruction.mem --dmem ../system/system.srcs/sources_1/imports/terminal_data.mem
```

Linux 主机安装 pyserial 后同样使用 `python3 uart_load.py /dev/ttyUSB0`，设备名以实际枚举为准。Windows 板载 COM 口默认由 Windows Python 打开，WSL 仅用来交叉编译，不默认假设串口已转交 WSL。

逐字确认和完整读回优先保证可核对性，整份传输需要数分钟，USB 串口延迟较大时可能更久。不要在脚本运行时同时用其他终端发送内容。软复位不恢复 BRAM 上电初值；中途加载的内容会保留，恢复原版需重新下载配套备份镜像或重新烧录保存的 bitstream。此协议没有双镜像原子切换或掉电回滚。

### 下载协议

固定 115200、8O1，无流控。每行一个命令，以 LF 或 CRLF 结束，必须等待完整响应再发送下一行。地址是所选区域内的 **32 位字索引**，不是系统字节地址。

| 请求 | 作用 | 正常响应（均以 LF 结束） |
| --- | --- | --- |
| `i` / `d` | 选择指令区 / 数据区，索引清零 | `K` |
| `@XXXXXXXX` | 8 位十六进制字索引，必须在该区范围内 | `K` |
| `XXXXXXXX` | 8 位十六进制完整字，写后索引加一 | 总线写完成后 `K` |
| `v` | 读当前字，读后索引加一 | 8 位十六进制数据 |
| `r` | 清协议错误、选择指令区、索引清零；CPU 继续保持复位 | `K` |
| `q` | 无协议错误时请求退出，完整响应发完后交权给 CPU | `R` |

错误返回 `E`，并锁定 `q`，直到 `r` 清错。格式、边界、错误帧及总线错误会被检查。`i/d/@` 不清除错误；不要用 `r;q` 跳过失败镜像校验。主机工具只在双镜像全部校验通过后发 `q`。极端情况下 `q` 已发送但退出响应丢失，主机不能仅凭超时判断 CPU 是否已启动，应重新拨 SW14 进入加载模式再重载。

相比参考 `uart_debug`，保留 i/d/@/q/r 的主要用途，增加逐行确认、错误锁定与 v 读回。旧示例的无等待连续发送脚本不能原样使用。本项目脚本与新协议配套。

### 验证

`python -m unittest -v test_uart_load` 只测试主机协议处理，不连接串口。RTL 新增 `tb_lfsr8_cipher`、`tb_uart_loader`，并扩展 `tb_uart_device`；另需重新运行 `tb_soc_devices`、`tb_system`。本轮助手仅编译和静态展开，没有运行这些 RTL 仿真；综合、时序和真实串口上板仍需验收。
