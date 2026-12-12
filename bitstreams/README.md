# 已生成的 FPGA 上板文件

当前发布为 2026-12-12 19:18:53 生成的位流，包含当前 RV32IM 50 MHz、彩色终端与 eval、UART/加密/加载、AXI/DDR2、I/D Cache、800×600 DDR 图形及 AM 三帧绘图与终端恢复。启动界面和传感器迷宫尚未实现。

| 项目 | 内容 |
| --- | --- |
| 文件 | system_top.bit |
| 目标器件 | Nexys A7-100T，xc7a100tcsg324-1 |
| 生成工具 | Vivado 2020.2 |
| 文件大小 | 3825895 字节 |
| 系统／DDR VGA 时钟 | 50 MHz／40 MHz |
| 固件 | 同本次提交的两份工程 mem，见 software/firmware_manifest.json |

本次发布复制用户本地生成的位流及同次实现报告，没有重新生成位流。报告中 setup WNS=1.187 ns、TNS=0，hold WHS=0.017 ns、THS=0；28422 个需布线网络全部布线，路由错误为 0。这些数值反映报告中的现有约束，实板功能仍以实际测试为准。

## 烧录

获取仓库后，在 Vivado Hardware Manager 连接开发板，Program Device 选择本目录 system_top.bit。操作流程和测试命令见仓库根目录的《当前版本操作说明书.md》。无需为了使用发布位流而重新综合。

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
