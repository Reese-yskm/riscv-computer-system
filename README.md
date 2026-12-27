# MyOS · Nexys A7 上的 RISC-V 计算机系统

**Nexys A7-100T · RV32IM · Vivado 2020.2**

从五级流水线 CPU 到图形桌面，MyOS 在一块 FPGA 上完成取指、访存、显示、音频和输入。开发板可以独立运行终端和体感迷宫。加载本地媒体后，开场动画和动态壁纸会接入桌面。加载本地 NROM 卡带后，可以从桌面启动硬件 NES。

[English](README.en.md) · [上板](#上板) · [功能与设计](#功能与设计) · [从源码构建](#从源码构建) · [仿真与验证](#仿真与验证) · [项目结构](#项目结构) · [作者与来源](#作者与来源)

| MyOS 启动动画 | 动态壁纸播放 |
| :---: | :---: |
| ![代码雨中的 MyOS 标志与两位作者署名](docs/assets/myos-boot.png) | ![上杉绘梨衣与夕阳下的城市，屏幕上下保留黑边](docs/assets/myos-wallpaper.png) |

*两图取自上板演示照片，经 AI 校正透视和裁剪，部分细节经过重绘。*

演示壁纸《世界很温柔 —〈龙族〉上杉绘梨衣》由**志云**上传至 Wallpaper Engine 创意工坊。据上传者说明，原画面来自《龙族：卡塞尔之门》官方发布的动态壁纸，配乐取自《最后的旅行》伴奏片段。[创意工坊条目](https://steamcommunity.com/sharedfiles/filedetails/?id=3314492008) · [素材说明](docs/media-sources.md)

## 功能与设计

| 功能 | 实现与设计取舍 |
| --- | --- |
| RV32IM CPU | 50 MHz 五级流水线，前递与停顿处理数据依赖。取指和数据缓存各 4 KiB，性能计数器可观察访存和乘除等待。 |
| DDR 与显示 | 128 MiB DDR2 通过 AXI 连接 CPU 和显示逻辑。VGA 从行缓存扫描 800×600 RGB444 图像，帧边界切换显示槽，避免绘制过程露出半帧。 |
| 动态壁纸 | PC 端按两个显示槽分别编码差分帧。JTAG 写入 DDR 后，硬件按包更新图像，CPU 补充 PCM 样本。开场约 4 秒，壁纸约 30 秒。 |
| 图形桌面 | 方向键选择应用，Enter 打开。应用退出时先准备桌面再交接显示。每次进入终端都清空上次的输入和历史。 |
| 体感迷宫 | ADXL362 测量倾斜，软件处理碰撞、摩擦和反弹。三档随机地图支持同图竞速，青色幽灵重放同图最快通关轨迹。Easy 动态视角由 CPU 绘制 320×180 场景，硬件放大至 640×360，HUD 保持全分辨率。 |
| 硬件 NES | 由 FPGA 内的兼容核、PPU 和 APU 运行游戏，RV32IM 管理卡带、输入和退出。 |
| 终端与 AM | 彩色终端支持补全、历史、表达式求值和串口输入。AM 提供打字游戏和 Dhrystone 测试。串口可直接更新两份启动镜像。 |

## 上板

**快速体验** · 使用 Easy 验收版，固件已内置。下载同一目录的 [MyOS_NexysA7_100T.bit](release/maze-easy/MyOS_NexysA7_100T.bit) 和 [MyOS_NexysA7_100T.ltx](release/maze-easy/MyOS_NexysA7_100T.ltx)，可用 [SHA-256 清单](release/maze-easy/SHA256SUMS) 核对文件。

1. 接好 USB-JTAG、VGA 和 PS/2 键盘。需要声音时将耳机或有源音箱接到 J8。SW14、SW15 均拨到 0。
2. 在 Vivado 2020.2 Hardware Manager 中选择 Open Target → Auto Connect → Program Device。分别选择上述位流和探针文件。
3. 在 `MyOS >` 提示符下输入 `about` 检查 DDR 状态。输入 `maze`，依次选择难度和规则，放平开发板完成校准，再倾斜控制小球。

**图形桌面** · 首次使用请先按下方步骤[加载媒体包](#开场与动态壁纸)。开场结束或按键跳过后进入桌面。媒体包已加载时，可从终端按 Esc 返回桌面。

![MyOS 图形启动器设计预览](docs/assets/myos-launcher.png)

*图形启动器早期设计预览。验收版还增加了 MARIO 入口，使用方向键选择应用，按 Enter 打开。*

| 入口 | 操作 |
| --- | --- |
| ABOUT | 查看平台参数、DDR 状态与运行时间 |
| TILT MAZE | V 切换视角，R 同图重赛，N 换图，Esc 返回 |
| TYPING | 桌面直接以中速开始，终端输入 `type` 可选速度 |
| TERMINAL | `ls -l` 查看命令，`eval (2+3)*4` 求值，Ctrl+L 清屏，Esc 回桌面 |
| MARIO | 先加载本地卡带，Enter 开始，方向键移动，J 跳跃，K 加速，Esc 退出 |

### 开场与动态壁纸

在仓库根目录用 PowerShell 执行以下命令。准备约 30 秒、60 fps、带音轨的本地视频，替换示例路径。已有完整媒体包可跳过转换。

~~~powershell
python -m pip install numpy opencv-python Pillow imageio-ffmpeg
python tools/boot/pack.py "D:/media/wallpaper.mp4" tools/boot/pack
~~~

在 Hardware Manager 刷新设备，确认出现 hw_axi。在 Vivado Tcl Console 执行以下命令，替换仓库路径。

~~~tcl
source {D:/riscv-computer-system/tools/boot/load.tcl}
~~~

等待 MyOS ready。按 BTND 重播开场，任意键提前进入桌面，桌面 Esc 重播壁纸。断电或重新配置后需重新加载。详见[媒体工具](tools/boot/README.md)。

### 本地 NES 卡带

烧录后在 Hardware Manager 选中并刷新器件，确认出现 `hw_axi`。在 **Vivado Tcl Console** 执行以下命令，将卡带路径和工程路径换成本机路径。

~~~tcl
set ::myos_nes_rom {D:/path/to/your-cartridge.nes}
source {D:/path/to/riscv-computer-system/software/mario/load_nes.tcl}
~~~

看到 `NROM cartridge ready` 后，桌面选择 MARIO，或在 Terminal 输入 `mario`。Enter 开始，方向键或 WASD 移动，J／Z／空格跳跃，K／X 加速，Esc／Q 退出。支持 iNES 1.0 Mapper 0、16 或 32 KiB PRG、8 KiB CHR、无 trainer。断电或重新配置 FPGA 后，需重新加载 DDR 资源。 [NROM 上板说明](software/mario/README-NROM.md)

## 从源码构建

在 WSL/Linux 的仓库根目录执行。默认使用 `riscv64-unknown-elf-` 工具链，目标为 RV32IM/ILP32。

~~~bash
make -C software check
make -C software
cp software/build/instruction.mem system/system.srcs/sources_1/imports/instruction.mem
cp software/build/data.mem system/system.srcs/sources_1/imports/terminal_data.mem
~~~

在 Windows 打开 [Vivado 工程](system/system.xpr)，顶层为 `system_top`。或在仓库根目录运行下列批处理，Vivado 路径以本机安装位置为准。

~~~powershell
$env:MYOS_BITSTREAM_OUTPUT = 'release/local-build'
& 'F:/Xilinx/Vivado/2020.2/bin/vivado.bat' -mode batch -source system/build_myos_nes.tcl
~~~

按上述命令构建时，位流、探针和报告输出到 `release/local-build/`。 [固件与位流清单](software/firmware_manifest.json)

## 串口

在仓库根目录打开 PowerShell，安装 pyserial 并查看可用端口。将下方的 COM6 换成实际端口。

~~~powershell
python -m pip install pyserial
python -m serial.tools.list_ports
~~~

**终端交互** · SW14 拨到 0，SW15 拨到 1。串口参数为 115200、8O1、无流控。按 Ctrl+X 退出电脑端终端。

~~~powershell
python -m serial.tools.miniterm COM6 115200 --parity O --eol CRLF --raw --exit-char 24
~~~

**更新固件** · 关闭占用串口的终端，将 SW14 从 0 拨到 1。加载器使用 921600、8O1，完成后将 SW14 拨回 0。

~~~powershell
cd software
python uart_load.py COM6 --imem ../system/system.srcs/sources_1/imports/instruction.mem --dmem ../system/system.srcs/sources_1/imports/terminal_data.mem
~~~

涉及 RTL、字符 ROM 或 IP 的更新，需要重新生成位流。[串口与固件说明](software/README.md)

## 仿真与验证

验收版 Vivado 实现报告记录建立裕量 +1.316 ns、保持裕量 +0.019 ns，布线错误 0，BRAM 使用 134/135 Tile。VGA 刷新约 60.32 Hz，游戏帧率尚未单独测量。[实现报告](release/maze-easy/README.md) · [仿真入口和通过条件](docs/simulation.md)

## 项目结构

下面列出主要目录和入口文件。硬件从 `system_top.v` 开始，固件从 `startup.S` 进入 `main.c`。

~~~text
riscv-computer-system/
├── system/
│   ├── system.xpr                    Vivado 工程
│   ├── build_myos_nes.tcl            综合、布局布线与位流生成
│   └── system.srcs/
│       ├── sources_1/
│       │   ├── new/                  RTL 源码
│       │   │   ├── system_top.v      板级顶层
│       │   │   ├── cpu_core.v        五级流水线
│       │   │   ├── ddr_video.v       显存扫描与行缓存
│       │   │   ├── boot_player.v     差分帧与音频播放
│       │   │   ├── nes_hardware.v    NES 板级接口
│       │   │   └── nes_core/         6502 兼容核、PPU 与 APU
│       │   └── imports/              启动镜像与字模
│       ├── constrs_1/                引脚与时序约束
│       └── sim_1/new/                RTL 测试台
├── software/
│   ├── Makefile                      RV32IM 固件构建入口
│   ├── startup.S                     启动与栈初始化
│   ├── main.c                        主循环
│   ├── shell.c                       终端命令
│   ├── boot.c                        开场与桌面切换
│   ├── launcher.c                    图形菜单
│   ├── maze.c                        地图、物理与竞速
│   ├── maze_view.h                   迷宫投影与绘制
│   ├── mario.c                       卡带、手柄与退出控制
│   ├── mario/load_nes.tcl            本地卡带加载
│   ├── am/                           AM 平台适配、应用与主机测试
│   ├── tests/                        终端与编辑器测试
│   └── uart_load.py                  串口更新启动镜像
├── hardware/advanced/                DDR、AXI 工程与仿真脚本
├── tools/boot/
│   ├── pack.py                       本地视频转换
│   ├── load.tcl                      JTAG 媒体加载
│   └── tb_boot.sv                    播放链路仿真
├── release/maze-easy/                验收位流、探针和实现报告
├── docs/                             系统设计、仿真说明与展示图片
└── bitstreams/                       历史位流
~~~

**从功能读源码**

- CPU 取指到访存 · [流水线](system/system.srcs/sources_1/new/cpu_core.v) → [总线互连](system/system.srcs/sources_1/new/soc_interconnect.v) → [缓存与 DDR](hardware/advanced/README.md)
- 开场到桌面 · [媒体转换](tools/boot/pack.py) → [硬件播放](system/system.srcs/sources_1/new/boot_player.v) → [界面切换](software/boot.c) → [菜单绘制](software/launcher.c)
- 体感迷宫 · [加速度采样](system/system.srcs/sources_1/new/accel_device.v) → [运动与碰撞](software/maze.c) → [场景绘制](software/maze_view.h) → [VGA 输出](system/system.srcs/sources_1/new/ddr_video.v)

[文档索引](docs/README.md) · [系统架构](docs/architecture.md) · [显示与桌面](docs/display.md) · [体感迷宫](docs/maze.md) · [历史位流](bitstreams/README.md)

## 作者与来源

MyOS 由 [@Reese-yskm](https://github.com/Reese-yskm) 和 [@zbn251240058](https://github.com/zbn251240058) 共同完成。

项目原创且有权授权的代码采用 [GPL-2.0](LICENSE)，第三方代码、字体和厂商 IP 按各自许可处理，范围见[许可说明](LICENSING.md)和[第三方清单](THIRD_PARTY_NOTICES.md)。

游戏 ROM、壁纸原片、配乐和转换后的媒体包由用户在本地准备。转换和上板方法见[开场工具说明](tools/boot/README.md)。
