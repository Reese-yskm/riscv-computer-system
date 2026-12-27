# 仿真与主机验证

[项目首页](../README.md) · [RTL 测试文件](../system/system.srcs/sim_1/new/) · [验收版实现报告](../release/maze-easy/README.md)

## Vivado 2020.2 / XSim

在仓库根目录打开 PowerShell。脚本默认使用 F:/Xilinx/Vivado/2020.2/bin，安装在其他位置时传入 -VivadoBin。每次选择一个测试即可。脚本在临时目录下按测试名保存编译、展开和仿真日志，检测到成功标志才返回成功。

~~~powershell
./hardware/advanced/run_tests.ps1 -Top tb_ddr_video
./hardware/advanced/run_tests.ps1 -Top tb_boot
./hardware/advanced/run_tests.ps1 -Top tb_nes_hardware
~~~

| 测试 | 覆盖范围 | run.log 成功标志 |
| --- | --- | --- |
| tb_ddr_video | 行缓存、像素扫描、背压和帧边界 | RESULT: PASS |
| tb_boot | 合成数据包写入和 PCM 队列 | BOOT PASS |
| tb_nes_hardware | 原创短程序、手柄、像素、音频与退出 | NES hardware smoke PASS |
| tb_cpu_core | 指令执行、流水线与停顿 | RESULT: PASS |
| tb_cached_fetch_cancel | 复位后处理旧取指响应 | RESULT: PASS |
| tb_cache_cpu / tb_ddr_cache | CPU 与缓存访问、指令更新 | RESULT: PASS |
| tb_axi_bridge / tb_ddr_multiframe | 总线桥接、帧槽切换 | RESULT: PASS |

省略 -Top 时运行原有七项 CPU、缓存与显示测试。开场和 NES 用例使用测试数据，无需本地媒体包或游戏卡带。其余测试台可在 Vivado 工程的 Simulation Sources 中选择对应顶层，涉及板级 IP 的测试需先准备相应仿真模型。

## 软件主机验证

在 Linux 或 WSL 的仓库根目录使用原生 GCC 和 Python 3。以下命令只测试迷宫。将 maze 替换为 editor、console 或 am 可选择其他模块。程序返回 0 表示通过。

~~~bash
python3 software/am/tests/run_host_tests.py --only maze
~~~

## 结果判读

`tb_ddr_video` 使用 AXI 内存模型检查像素和行读取，运行日志应显示 `Errors: 0`。模型覆盖读请求和响应时序，板上还需通过 ABOUT 确认 DDR 校准状态。

`tb_boot` 使用测试数据检查写入和音频队列。

`tb_nes_hardware` 将原创短程序写入卡带存储，检查手柄输入、像素输出和退出。出现失败时从对应测试目录的 `compile.log`、`elaborate.log` 和 `run.log` 定位阶段。
