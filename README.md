# 仓库使用方法

**当前版本（2026-12-14）：已整合同伴的倾斜迷宫、MyOS 启动展示、动态壁纸及音乐、JTAG 资源加载、about 和 type 初始化优化。最新源码及两份 MEM 已更新。tools/boot/MyOS_showcase.bit 为本日通过时序的展示版，尚未包含其后完成的 type 初始化优化，实板音画效果待确认。旧 bitstreams/system_top.bit 是 12 月 12 日版本。详细步骤见[操作说明书](当前版本操作说明书.md)和[开场加载说明](tools/boot/README.md)。**

仓库地址：https://github.com/Reese-yskm/riscv-computer-system

私有仓库需要先接受协作邀请，并使用受邀的 GitHub 账号完成身份验证。

迷宫上板、玩法、实现原理和交接步骤见 [Nexys A7 体感迷宫实现与上板说明](迷宫实现说明.md)。

## Windows 获取仓库

在 PowerShell 中进入准备存放项目的目录，再执行：

```powershell
git clone https://github.com/Reese-yskm/riscv-computer-system.git
cd riscv-computer-system
```

使用 Vivado 2020.2 打开 `system/system.xpr`。本地盘符和目录可以自行选择，不要求与其他组员一致。

首次打开若提示 IP 生成文件缺失，生成 clk_wiz_ddr、boot_jtag 和 DDR Block Design 的 Output Products。系统 50 MHz 时钟由 RTL 中的 MMCM 产生。

## WSL 获取仓库

如果还要使用 Windows 版 Vivado，应将仓库放在 Windows 本地磁盘上。下面以 D 盘的 `DigitalDesign` 目录为例：

```bash
mkdir -p /mnt/d/DigitalDesign
cd /mnt/d/DigitalDesign
git clone https://github.com/Reese-yskm/riscv-computer-system.git
cd riscv-computer-system
```

此目录在 Windows 中对应 `D:\DigitalDesign\riscv-computer-system`。Windows 版 Vivado 从这个盘符路径打开工程，WSL 可在 `/mnt/d/...` 中编译软件。

如果 Windows 已克隆仓库，WSL 直接进入对应的 `/mnt/盘符/...` 目录即可，不必重复克隆。

不要用 Windows 版 Vivado 从 `\\wsl$\...` 或 `\\wsl.localhost\...` 路径打开 WSL 内部的工程，Vivado 会提示不支持 UNC 路径。

## Linux 获取仓库

在终端执行：

```bash
git clone https://github.com/Reese-yskm/riscv-computer-system.git
cd riscv-computer-system
```

Linux 中运行硬件工程需要安装对应的 Linux 版 Vivado；使用 Windows 版 Vivado 时，按上面的 Windows 或 WSL 方法放置仓库。

## Windows PowerShell 串口终端

在通过 USB 连接开发板的 Windows 电脑上操作。按 Win + X 打开“终端”或“Windows PowerShell”；这些命令不要求在仓库目录下执行。

首次使用先安装 Python 3，并在 PowerShell 中安装 pyserial：

```powershell
python -m pip install pyserial
```

在设备管理器中展开“端口（COM 和 LPT）”，找到开发板对应的 USB Serial Port，记下 COM 编号。下面以 COM6 为例，其他电脑必须替换成实际编号：

```powershell
python -m serial.tools.miniterm COM6 115200 --parity O --eol CRLF --raw --exit-char 24
```

参数含义：COM6 为端口，115200 为波特率，`--parity O` 为奇校验（字母 O），`--eol CRLF` 设置回车换行，`--raw` 保留原始控制／颜色序列，`--exit-char 24` 将电脑终端退出键设为 Ctrl+X。数据格式为 8 数据位、奇校验、1 停止位（8O1）；不启用流控和本地回显。颜色显示还需要电脑终端支持 ANSI。

开发板烧录配套 bitstream 后，设置 SW14=0（普通运行）、SW15=1（串口输入）。连接后按 Enter 获取提示符，再输入 `hello` 并回车，预期收到 `Hello World!`。普通输出同时送到 VGA 和串口；命令和加密测试详见 [当前版本操作说明书](当前版本操作说明书.md)。

| 操作 | 按键或方式 |
| --- | --- |
| 关闭电脑串口终端并释放端口 | Ctrl+X；不会停止开发板 CPU |
| 退出开发板 crypt 加密模式 | Ctrl+]，返回 MyOS 提示符；不关闭电脑串口终端 |
| 切换回 PS/2 键盘输入 | SW15 拨到 0 |

运行串口程序下载脚本前，先用 Ctrl+X 退出此终端，避免两个程序同时占用同一 COM 口。设备管理器只用来查看端口，不是在那里输入命令或打开收发窗口。

## 设置自己的提交身份

每台电脑首次使用该仓库时，在仓库目录内执行，将示例内容替换成自己的信息：

```bash
git config user.name "你的名字或 GitHub 用户名"
git config user.email "你自己的 GitHub 已验证邮箱"
```

提交身份不等于登录凭据。推送时如出现身份验证提示，使用自己的 GitHub 账号完成验证。

## 获取其他组员的更新

开始修改前，在仓库目录内执行：

```bash
git pull --ff-only
```

更新工程前先关闭 Vivado，拉取完成后重新打开。如果本地有未提交修改，先保存并提交自己的修改。若提示分支已分叉或存在冲突，先处理合并，不要强制覆盖。

## 上传自己的修改

保存文件并关闭 Vivado 后，在仓库目录内依次执行：

```bash
git status
git add README.md system/system.xpr system/system.srcs
git diff --cached --stat
git commit -m "说明本次修改内容"
git push
```

上面的 `git add` 上传说明文档和完整 Vivado 工程源文件。以后新增 `software` 等目录时，还需明确加入相应目录，例如 `git add software`。提交前检查暂存列表，确认包含本次需要共享的文件。

必须一起共享 `.xpr`、RTL、头文件、约束、IP 配置 `.xci`、字模及程序初始化文件、仿真源码。仅上传 `.xpr` 无法在另一台电脑完整打开工程。缓存、仿真运行目录和综合产物按 `.gitignore` 排除，无需强制添加。

若 `git push` 提示远端已有新提交，先执行：

```bash
git pull --rebase
git push
```

若出现冲突，解决后执行 `git add <已解决的文件>` 和 `git rebase --continue`，完成后再推送。不要使用 `git push --force` 覆盖组员的提交。

## 多人协作

尽量避免同时修改同一个 RTL 文件或 `system.xpr`。修改工程文件、添加源码或调整 IP 时，先与组员协调；其他人拉取后重新打开工程。

Windows 与 WSL 操作同一份仓库时，依次使用 Git，避免同时提交、拉取或切换分支。


## 当前本地新增功能（2026-12-11，待重新生成硬件）

终端加入左右移动、中间插删、上下 8 条历史和 Tab 命令补全，最长 127 字符；不增加 Home/End、Ctrl 系列快捷键或 clear。输入未知命令后，板上 J8 音频输出一次约 80 ms 的提示音，其他音效暂未实现。

普通终端仍使用上面的 **115200、8O1** 命令；程序下载模式改为 **921600、8O1、二进制分块**，每块最多 256 字、只确认一次，不做 CRC 和全镜像读回。必须先重新生成并烧录本轮新 bitstream；仓库现有 bitstream 仍是修改前版本。

下载前 Ctrl+X 关闭 miniterm，SW14 从 0 拨到 1，在仓库根目录执行（COM6 替换为实际端口）：

```powershell
python software/uart_load.py COM6 --imem system/system.srcs/sources_1/imports/instruction.mem --dmem system/system.srcs/sources_1/imports/terminal_data.mem
```

成功后 SW14 拨回 0，再以 115200 打开普通终端。完整操作、恢复方法及本轮待验收项见 [当前版本操作说明书](当前版本操作说明书.md)。本轮只在本地修改、编译和静态检查，未运行 RTL 仿真，未上传。


## AM、图形游戏与 CPU 性能测试（2026-12-11，本地工作版）

AM 已整理到 `software/am/`，与现有 MyOS 一次编译，不再需要单独下载 AM 程序。运行 `type`，按 1/2/3 选速度，进入学长下落字母游戏的像素适配版，Esc 返回原终端；`bench [RUNS]` 运行 Dhrystone，`amtest` 查询 AM 能力。

本轮新增 640×480、16 色可编程调色板图形硬件，字符终端保留。**需重新生成并烧录新 bitstream；已发布的旧 bitstream 未更新。** 工程内两份 `.mem` 已同步为包含终端、AM、游戏及 benchmark 的同次构建。完整目录、支持范围和来源见 [AM 说明](software/am/README.md)，操作见 [当前版本操作说明书](当前版本操作说明书.md)。

用户已要求不再测试，本轮后续仅完成文件整理。未运行 RTL 行为仿真、综合、实现或上传；测试代码和待验收事项已保留。


## 发布状态补充（2026-12-11）

已删除 `typing`、`dry` 别名，只保留游戏命令 `type` 和性能命令 `bench`，其他终端命令保留。`bench` 新源码按配置、结果、毫秒耗时、吞吐量和课程参考分数分栏输出。相关命令表、补全和内置 man 已同步。

用户已实板反馈此前 AM／游戏及性能测试工作正常。本次已按用户后续要求重新交叉编译当前软件，并把同一次构建的指令／数据镜像成对更新到工程 imports。镜像包含 eval、精简后的 type／bench 命令及新版 bench 输出。指令镜像 16384 字，数据镜像 32768 字；未运行软件测试或 RTL 仿真，未生成新 bitstream，未提交／push。仓库 `bitstreams/system_top.bit` 仍是更早的发布产物，不包含本轮新增图形硬件；若使用当前源码，需要自行重新生成、烧录相应位流。不要把此前通过记录视为最近修改已验证。


## 终端整数表达式求值（2026-12-11，本地新增）

新增 `eval EXPRESSION`，支持括号、十进制／十六进制、算术、比较和逻辑短路，例如 `eval (2+3)*4` 输出 `20  (0x00000014)`。结果为有符号十进制与八位十六进制；表达式错误显示红字，不触发未知命令音效。输入 `man eval` 查看内置帮助，完整规则见 [当前版本操作说明书](当前版本操作说明书.md)。

本次已按用户后续要求重新交叉编译当前软件，并把同一次构建的指令／数据镜像成对更新到工程 imports。镜像包含 eval、精简后的 type／bench 命令及新版 bench 输出。指令镜像 16384 字，数据镜像 32768 字；未运行软件测试或 RTL 仿真，未生成新 bitstream，未提交／push。


### 当前软件镜像更新（2026-12-11）

本次已按用户后续要求重新交叉编译当前软件，并把同一次构建的指令／数据镜像成对更新到工程 imports。镜像包含 eval、精简后的 type／bench 命令及新版 bench 输出。指令镜像 16384 字，数据镜像 32768 字；未运行软件测试或 RTL 仿真，未生成新 bitstream，未提交／push。


## 进阶 AXI／DDR 硬件（2026-12-11）

已接入 AXI 外设桥接、MIG DDR2 与 800×600 DDR 显存/行缓存，仍保留 BRAM 启动和原终端显示。原软件镜像尚未使用新显示接口；本轮完成行为自检和工程检查，未综合或生成新 bitstream。请见 [AXI／DDR 接口与验证边界](hardware/advanced/README.md) 和 [操作说明书的进阶记录](当前版本操作说明书.md)。


## DDR 多帧与 Cache（2026-12-11）

新增 800×600 三帧显存提交、各 4 KiB I/D Cache、DDR 取指和 FENCE.I。保留 BRAM 启动，显存高区不缓存；相关行为自检和原系统回归通过。软件/AM 驱动未重新编译或迁移到 DDR，未综合/生成新位流或 push。寄存器、板级预算和验证边界见 [进阶说明](hardware/advanced/README.md)；操作记录见 [说明书](当前版本操作说明书.md)。


## AM DDR 图形接入（源码）

AM 绘图现已接入 DDR 800×600、RGB444 和三帧同步提交，`type` 按动态分辨率绘制，Esc 后恢复原终端；原生主机测试 2276 项通过。2026-12-12 已重新构建软件并更新两份工程 mem，尚未生成新位流或 push。操作及验证边界见 [说明书](当前版本操作说明书.md) 和 [AM 说明](software/am/README.md)。


构建清单：[firmware_manifest.json](software/firmware_manifest.json)。下一步直接打开 `system/system.xpr` 自行综合、实现、生成并烧录新位流，具体步骤见说明书末尾“收尾构建与自行综合烧录”。
