# 已生成的 FPGA 上板文件

**版本提示（2026-12-11）：此处仍为 13:26 发布的旧位流，未包含后续像素图形、AM 终端应用、快速二进制下载及未知命令音效等新增硬件。当前源码已经更新，不能将此文件当作当前源码的最新构建；使用新增功能需自行重新生成相应 bitstream。**

此目录保存开发者于 2026-12-11 生成的 bitstream，方便同伴获取后直接配置同型号开发板，无需先重跑综合。

| 项目 | 内容 |
| --- | --- |
| 文件 | system_top.bit |
| 设计顶层 | system_top |
| 开发板／目标器件 | Nexys A7-100T，xc7a100tcsg324-1 |
| 生成工具 | Vivado 2020.2 |
| bit 文件头生成时间 | 2026/12/11 13:26:01，开发电脑本地时间 |
| 发布时源码基线 | e70f378a39ab87f8186206b9fcc2c0e0f576ad05 |
| 系统时钟配置 | 50 MHz，VGA 像素推进率 25 MHz |
| 文件大小 | 3825895 字节 |

包含当前彩色终端与 ls/man/echo、RV32IM、UART、LFSR 加扰和串口程序／数据加载功能。欢迎背景图、启动动画及音频属于尚未实现的创意，不包含在此文件中。该文件复制自本地实现输出；本次上传没有重新执行综合、实现或 bitstream 生成。

## 使用

1. 获取本目录文件。私有仓库需要协作者权限。
2. 在 Vivado Hardware Manager 中连接 Nexys A7-100T。
3. Program Device 选择本目录 system_top.bit，等待配置完成。
4. 普通运行保持 SW14=0；SW15=0 为键盘输入、SW15=1 为串口输入。
5. 串口使用 115200、8O1、无流控。COM 编号以同伴电脑实际枚举为准，不固定为 COM6。

完整功能测试与串口下载见 [当前版本操作说明书](../当前版本操作说明书.md)。JTAG 配置不等于写入 Flash，不保证断电保存。

## 校验

SHA-256：

```text
588b082c5b7c6a546e3983907430fe64ff184153cd367fb4a5d74b63d56c94dc
```

Windows PowerShell：

```powershell
Get-FileHash .\bitstreams\system_top.bit -Algorithm SHA256
```

Linux（在本目录）：

```bash
sha256sum -c SHA256SUMS
```

## 本地生成报告

附 [实现后时序报告](system_top_timing_summary_routed.rpt) 和 [路由状态](system_top_route_status.rpt)。报告显示系统派生时钟为 50 MHz，当前用户指定约束全部满足：WNS=1.645 ns、TNS=0 ns、WHS=0.026 ns、THS=0 ns；路由错误为 0。bitgen 日志显示成功，0 Errors、0 Critical Warnings、46 Warnings。

不能把上述结果解释为所有接口约束及告警都已消除：报告仍列出 21 个缺少 input delay 的端口、31 个缺少 output delay 的端口、3432 个 multiple_clock 检查项；生成日志还有 RAMB 异步复位控制相关 REQP-1839 警告。完整外部接口时序及复位风险仍需进一步审查。本次保留实际产物和报告，没有通过修改约束或 RTL 来隐藏这些问题。

后续串口下载只改变开发板 RAM，不会更新仓库里的这个 bit 文件。硬件或自带初始化镜像变更后，需要重新构建并替换发布文件及校验值。
