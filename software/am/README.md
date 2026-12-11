# MyOS 内的 AM 与图形应用

本目录是现有 `am_nexys_a7` 平台适配与课程参考应用在当前工程中的整合。MyOS、游戏和性能测试链接成同一个 RV32IM／ILP32 程序，不再轮流下载独立镜像；应用以函数调用运行，正常结束返回终端。独立原目录 `F:/DigitalDesign/am_nexys_a7` 保留，没有搬入旧 build 或外部机器路径。

| 命令 | 效果 |
| --- | --- |
| `type` | 启动学长下落字母游戏的本板适配版；数字 1/2/3 选择快/中/慢，Esc 返回终端 |
| `bench [RUNS]` | Dhrystone 整数性能测试；默认 10000 次，允许 100～1000000 次 |
| `amtest` | 显示 AM 平台、图形、键盘和计时器能力；它是配置查询，不代表硬件自检通过 |

### 启动游戏并返回终端

1. **先重新生成并烧录本轮硬件 bitstream**。新增像素显存和第九个总线目标，不能仅向旧硬件下载软件就获得图形功能。现有已发布 `.bit` 未覆盖。
2. 正常启动仍进入原 MyOS。VGA 显示器连接开发板，SW14=0。直接接板子的键盘使用 SW15=0；电脑串口输入使用 SW15=1、115200／8O1，且仍需 VGA 查看图形。
3. 输入 `type` 并回车。出现选择说明后，按数字 **1=快、2=中、3=慢**，不需要再次回车。
4. VGA 切到紫色背景的像素游戏。白色字母下落；按对应字母，命中后变绿反弹；漏掉变红；误击增加 Wrong。上方显示 Hit／Miss／Wrong。大小写使用同一字母键号。
5. 按 **Esc** 退出。字符画面、颜色和光标恢复，命令历史继续保留，出现新提示符后可以再次启动游戏。串口保留文字交互记录，不传输 VGA 像素画面。

游戏沿用学长的 30 FPS 逻辑时间步进；真实绘图帧率待上板验收。不是此前的“30 秒输入固定单词”版本，也没有添加其他操作音效。

### CPU 性能测试

```text
amtest
bench
bench 50000
bench 10000
```

测试打印 RV32IM、50 MHz、GCC 版本及当前 `-O1` 配置，随后输出 Dhrystone PASS／FAIL、运行次数、微秒耗时及每秒迭代数。计时区间不打印；完成后自动回到终端，可重复运行。新源码还显示沿用学长工程旧标尺的课程参考分数，参考 CPU 为 Intel Core i7-7700K @ 4.20 GHz、参考分为 100000；不表示同条件实测或 CPU 型号等价。DMIPS、CPI 和 CoreMark 未实现，不把主机测试耗时作为 FPGA 成绩。

## 目录和分层

```text
software/
├── main.c、shell.c、editor.c…     原 MyOS，继续使用统一入口
├── Makefile                     一次构建终端、AM、游戏与 benchmark
├── uart_load.py / gen_mem.py     共用下载和镜像工具
├── am_apps.h                    终端可见的应用入口
├── am/
│   ├── include/                 PA 类型、AM API、klib 与图形扩展接口
│   ├── platform/nexysa7/        TRM、IOE、GPU 与应用调用适配
│   ├── klib/                    本次应用需要的运行库
│   ├── assets/font_az.c         共用只读字模
│   ├── apps/typing/game.c       学长下落字母游戏适配版
│   ├── apps/dhrystone/dry.c     学长 Dhrystone 适配版
│   ├── upstream/               未修改参考原文、固定提交和来源说明
│   └── tests/                  原生主机测试及运行工具
└── build/                       忽略的统一构建产物、AM 对象和两份镜像
```

终端只依赖 `../am_apps.h`，AM 应用使用 AM／klib API。平台层复用现有 UART、键盘 FIFO、计时器和终端上下文；GPU 寄存器仅集中在平台侧。没有第二个 main 或启动段，不依赖另一个位置的 `ics2026/abstract-machine`。

TRM 的 `putch` 复用 MyOS 输出，`heap` 位于 BSS 与 4 KiB 保留栈之间；`halt()` 仍为诊断停止，不用于游戏的正常退出。简化分配器按应用重置，`free` 不逐块回收。应用共享地址空间，没有进程隔离、任务调度、通用 ELF 加载或 CTE／VME／MPE 支持。

游戏使用的显示切换/HUD 通过 `am-graphics.h` 项目扩展实现；若以后运行同一应用于 NEMU，仍需给 NEMU 实现此扩展。本轮没有新增 NEMU 后端，不宣称当前程序已经在 NEMU／FPGA 双端验收。

## 构建和镜像

在 software 目录使用现有 WSL／Linux 工具链：

```bash
make -B
```

Windows 示例：

```powershell
wsl -d Ubuntu-24.04 --cd /mnt/f/DigitalDesign/riscv-computer-system/software --exec make -B
```

无需进入本目录单独 make。统一产物仍为 `software/build/main.elf`、`instruction.mem`、`data.mem`。当前构建 .text 25464 字节，.rodata 6536 字节，.data 308 字节，BSS 末端 0x001138A4，低于 0x0011F000 栈底。工程 imports 中已成对更新同一次构建的 `instruction.mem` 和 `terminal_data.mem`。

本轮硬件首次生成并烧录后，后续兼容的纯软件修改可继续使用统一 921600／8O1 下载脚本更新两份镜像，下载后回到 MyOS，无需单独切换 AM 镜像。

## 支持范围

### 图形硬件及 AM 接口

显示为 640×480，16 色可编程 RGB444 调色板，单帧缓冲。CPU 的逻辑像素窗口每字节一个像素、低四位有效，物理像素位存储约 150 KiB；实际 BRAM 分配和时序以今后的综合／实现报告为准。字符和颜色属性显存独立保留，原 VGA 时序、25 MHz 像素推进和两拍显示流水不变，没有新增板级引脚或时钟域。

| 地址／偏移 | 含义 |
| --- | --- |
| `0x00700000 + 0x00` | 模式，32 位写 0=字符、1=图形；复位返回字符模式 |
| `+0x04` / `+0x08` | 只读宽 640／高 480 |
| `+0x0C` | 只读格式 `0x410`：4 位索引、16 色 |
| `+0x10` | 只读帧计数，AM sync 等待下一帧边沿 |
| `+0x40`～`+0x7C` | 16 个 RGB444 调色板寄存器 |
| `0x00800000`～`0x0084AFFF` | 307200 个逻辑像素字节，支持字节掩码读写，每字节高四位读 0 |

标准 `AM_GPU_FBDRAW` 接收 0x00RRGGBB 像素并裁剪矩形，在平台驱动内转为调色板索引。调色板共 16 项，预置 4 种常用色，其余颜色优先占空槽，满后选择已有最近色；不承诺任意 24 位真彩。`sync` 等待帧边沿，不是双缓冲交换，因此仍可能有扫描撕裂。

标准 IOE 另提供 UART、64 位微秒计时和键盘事件。PS/2 支持主键、扩展键及按下／松开；串口游戏输入提供字母、数字、空格、回车与 Esc 的按下事件。无 RTC，音频流／磁盘／网络配置报告不存在；已有未知命令提示音继续通过 GPIO 独立工作，不冒充 AM_AUDIO 播放设备。

`am-graphics.h` 是项目额外的显示准备／切换／HUD 接口，不是标准 AM 寄存器；应用不直接使用板级地址。未来 AXI／DDR 显存调整集中在平台驱动、存储控制和链接／启动配置；游戏通过 AM 绘图，不需要把当前地址散落到应用里。

## 来源与本板适配

学长工程：[BryanHeBY/NJU_DigitalDesignProject](https://github.com/BryanHeBY/NJU_DigitalDesignProject)。固定提交、文件路径、SHA256 和修改区别见 [upstream/PROVENANCE.md](upstream/PROVENANCE.md)。参考原文与实际构建源码分开保存，保留 Dhrystone 原作者说明；不将参考游戏算法标注为原创。

## 验证记录和预留测试

本轮已完成本地整合、软件交叉编译及配套镜像更新。在用户要求停止测试之前，主机命令／显示检查 8312 项、编辑／输入检查 53221 项、AM 应用检查 828 项及 Python 下载协议 6 项通过；RTL 编译与 system_top、tb_gpu_device、tb_audio_beep、tb_uart_loader、tb_soc_devices、tb_system 静态展开完成。这些均不是实板结果。本轮没有运行 RTL 行为仿真、综合、实现、生成新 bitstream 或上传；用户随后明确要求不再测试，后续只完成文件和文档整理。

测试源已留在文件中，用户需要时再运行。本轮用户停止测试后，不再执行以下命令。

原生主机测试入口（不是 RISC-V 编译器）：

```powershell
python am/tests/run_host_tests.py --cc C:/msys64/ucrt64/bin/gcc.exe
```

Linux 安装了普通 GCC 时可用 `python3 am/tests/run_host_tests.py --cc gcc`。该工具检查命令、编辑、AM 按键和矩形裁剪、Dhrystone 重复执行、游戏重复启动／退出、命中／漏字／误击和 HUD，及串口块协议。主机模型推进帧计数和输入，不能替代实板 GPU 时序或 FPS 验收。

待用户自行验收的 RTL 顶层：`tb_gpu_device`、`tb_soc_devices`、`tb_system`；另保留上一轮 `tb_uart_loader`、`tb_audio_beep`。图形测试覆盖第九路译码、字节写、边界、背压、复位、帧计数及 VGA 两拍对齐；没有记录为仿真 PASS。

尚未实现：AXI／DDR、DMA、双帧缓冲、图形加速、启动页面、传感器迷宫、额外音效、CoreMark，以及操作系统／进程隔离。


## 发布状态补充（2026-12-11）

已删除 `typing`、`dry` 别名，只保留游戏命令 `type` 和性能命令 `bench`，其他终端命令保留。`bench` 新源码按配置、结果、毫秒耗时、吞吐量和课程参考分数分栏输出。相关命令表、补全和内置 man 已同步。

用户已实板反馈此前 AM／游戏及性能测试工作正常，但最近这次命令精简与输出调整按要求未编译、未测试。工程内两份 `.mem` 仍来自调整前的 AM 整合构建，尚含旧别名及旧输出；应先在 software 重新执行 `make -B`，再成对更新工程镜像或通过新版硬件串口加载新镜像。仓库 `bitstreams/system_top.bit` 仍是更早的发布产物，不包含本轮新增图形硬件；若使用当前源码，需要自行重新生成、烧录相应位流。不要把此前通过记录视为最近修改已验证。
