# 系统架构

[项目首页](../README.md) · [显示与桌面](display.md) · [体感迷宫](maze.md) · [仿真](simulation.md)

MyOS 从片上 BRAM 启动。CPU 通过内存映射寄存器控制外设，DDR2 存放图像、媒体包和卡带。显示控制器独立读取显存，CPU 可以在屏幕扫描期间绘制下一帧。

```mermaid
flowchart LR
    CPU["RV32IM · 50 MHz"] -->|取指| IM["指令 BRAM"]
    CPU -->|读写| DM["数据 BRAM"]
    CPU -->|DDR 访问| Cache["I/D Cache 与直通路径"]
    CPU -->|MMIO| IO["键盘、串口、计时器、传感器"]
    CPU -->|控制| Video["显示与媒体控制"]
    Cache --> AXI["AXI 互连"]
    JTAG["JTAG AXI"] --> AXI
    Video -->|读写| AXI
    AXI --> MIG["MIG / DDR2"]
    Video --> VGA["VGA"]
    CPU -->|卡带与手柄| NES["NES 核心"]
    NES --> VGA
```

图中按功能归纳数据路径。板级连线和地址定义见 [system_top.v](../system/system.srcs/sources_1/new/system_top.v) 和 [soc_defs.vh](../system/system.srcs/sources_1/new/soc_defs.vh)。

## 从复位到第一条命令

复位后 PC 从 `0x00000000` 开始取指。[startup.S](../software/startup.S) 设置栈顶、清零 BSS，再调用 [main.c](../software/main.c)。终端循环处理键盘或串口输入，同时轮询开场按钮和媒体包状态。

| 起始地址 | 容量 | 用途 |
| --- | --- | --- |
| `0x00000000` | 64 KiB | 指令 BRAM，初始化文件为 `instruction.mem` |
| `0x00100000` | 128 KiB | 数据 BRAM，包含静态数据和栈，初始化文件为 `terminal_data.mem` |
| `0x80000000` | 112 MiB | 可缓存 DDR，支持取指和数据访问 |
| `0x87000000` | 16 MiB | 不可缓存 DDR，供显示及共享数据使用 |

## 一次取指和一次写屏

[取指单元](../system/system.srcs/sources_1/new/cpu_fetch.v) 为在途请求预留队列位置。分支重定向后，旧请求仍要完成握手，返回的旧指令会被丢弃。DDR 取指经过 I-Cache，写入新指令后执行 `FENCE.I`，使缓存失效并重新取指。

绘制时，CPU 写入不可缓存的后台帧槽。提交后，显示控制器在帧边界更新前台地址。软件读取确认序号后才能复用旧前台。这样可以避免扫描到正在修改的画面。

[AXI、缓存与寄存器](../hardware/advanced/README.md) · [固件与串口](../software/README.md) · [硬件 NES](../software/mario/README-NROM.md)
