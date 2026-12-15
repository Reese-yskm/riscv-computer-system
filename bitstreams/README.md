# 历史 FPGA 位流

本目录保留基础系统和后续迷宫版本的位流。结项演示使用从当前源码生成的 `MyOS_NROM.bit`，详见[结项上板步骤](../README.md#上板)。

## 基础版 system_top.bit

2026-12-12 19:18:53 构建，包含 50 MHz RV32IM、彩色终端与 eval、UART、AXI/DDR2、I/D Cache、800×600 DDR 图形及 AM 三帧绘图与终端恢复。

| 项目 | 内容 |
| --- | --- |
| 文件 | system_top.bit |
| 目标器件 | Nexys A7-100T，xc7a100tcsg324-1 |
| 生成工具 | Vivado 2020.2 |
| 文件大小 | 3825895 字节 |
| 系统／DDR VGA 时钟 | 50 MHz／40 MHz |
| 固件 | 2026-12-12 构建时嵌入的 BRAM 初始镜像 |

该位流附带同次构建的实现报告。报告中 setup WNS=1.187 ns、TNS=0，hold WHS=0.017 ns、THS=0；28422 个需布线网络全部布线，路由错误为 0。这些数值反映报告中的现有约束，实板功能仍以实际测试为准。

## 烧录

复现基础版时，在 Vivado Hardware Manager 连接开发板，通过 Program Device 选择本目录的 `system_top.bit`。可直接使用该文件。

硬件或自带初始化镜像变更后，需要重新生成位流并更新发布文件。串口加载仅更新开发板 RAM，不改变此 bit 文件。

## 校验

在本目录下执行：

```powershell
Get-FileHash .\system_top.bit -Algorithm SHA256
```

Linux：

```bash
sha256sum -c SHA256SUMS
```

校验值见 SHA256SUMS。配套报告为 system_top_timing_summary_routed.rpt 与 system_top_route_status.rpt。
