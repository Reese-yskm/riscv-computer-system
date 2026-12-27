# MyOS Easy 动态迷宫

## 上板

1. 用 Vivado Hardware Manager 配置本目录的 `MyOS_NexysA7_100T.bit`，选择同目录的 `MyOS_NexysA7_100T.ltx`。
2. SW14 拨到 0 正常启动。使用板上键盘时将 SW15 拨到 0。
3. 在桌面打开迷宫，或在终端输入 `maze`。选 Easy 并放平校准。游戏内按 `V`，可在动态和固定视角间切换。
4. 用同一张图持续左右缓慢倾斜，再短促改变方向，比较两种视角的响应。返回终端时可查看 `peak draw`，单位是微秒，表示游戏记录到的最长绘制耗时。

位流将两份配套 MEM 嵌入启动内存。工程中的 [instruction.mem](../../system/system.srcs/sources_1/imports/instruction.mem) 和 [terminal_data.mem](../../system/system.srcs/sources_1/imports/terminal_data.mem) 可用于该位流的 UART 固件加载。只给旧位流下载两份 MEM 时，绘图会使用软件放大路径。

## 实现与验收

- Easy 动态视角按约 60 Hz 的间隔尝试更新。物理仍按 10 ms 推进，并在绘图期间继续采样和补进度。
- 软件渲染 320×180 的托盘。VGA 以 2 倍显示为 640×360，同一源扫描线使用两次。HUD 保持 800×600 输出。
- 墙面投影、遮挡和小球绘制由 RV32IM 执行。屏幕扫描和放大由 FPGA 执行。
- 主机回归和 VGA 像素仿真已通过。VGA 刷新率约 60.32 Hz，实板游戏帧率与操控延迟以实际测量为准。

## 实现报告

Vivado 2020.2 建立裕量 +1.316 ns，保持裕量 +0.019 ns，布线错误 0。

[时序](timing.rpt) · [资源](utilization.rpt) · [布线](route_status.rpt) · [SHA-256](SHA256SUMS)
