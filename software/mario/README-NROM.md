# MyOS 硬件 NROM 入口

硬件版 `mario` 使用通用 NES Mapper 0 核心。RV32IM 负责加载卡带数据、传入按键及退出，6502 兼容核、PPU 和 APU 在 FPGA 内独立运行。工程资源中只有通用核心和测试程序。卡带由用户从本机加载。

## 构建

旧版本综合完成后在布局前触发 `UTLZ-1`，占用 273 个 RAMB18 等效位置，目标只有 270 个。修正后把两帧缓冲最后 4096 个 36 位字放进 LUTRAM，其余 16384 个字留在 BRAM。两帧的尺寸、每字六个像素和读出延迟保持一致。

释放 BRAM 后，将 CHR 图块存储改为双时钟 BRAM。50 MHz 卡带上传端和 VGA 域的 PPU 读取端使用独立端口，卡带上传依然只在 NES 停止时开启。

Vivado 2020.2 已完成综合、布局布线和位流生成，最终 BRAM 用量为 **134/135 个 Tile**，建立裕量 **+0.922 ns**，保持裕量 **+0.021 ns**，布线错误为 0。XSim 用合成卡带验证 CPU、手柄、两类帧缓存的像素读回、音频输出和退出。小组已确认在实板加载并运行成功。实板记录未附位流哈希或单独的帧率测量。 [验收结果](../../README.md#5-验证结果与证据)

工程附带配套的两份 BRAM 初始镜像。使用 GUI 构建时，打开 `system/system.xpr`，确认 Design Sources 中有 `nes_hardware`，复位旧的综合运行，再执行 **Generate Bitstream**。生成后检查布线报告的 Setup 和 Hold 时序以及 BRAM 用量。GUI 的位流在 `system/system.runs/impl_1/system_top.bit`。

如果当前打开的工程里 `u_nes` 仍显示问号，先在 Vivado Tcl Console 运行下面的命令，看到 `NES source registration OK` 后继续生成位流。

```tcl
source {F:/DigitalDesign/riscv-computer-system/system/register_nes_sources.tcl}
reset_run synth_1
```

以后修改固件时，在 WSL 的工程 `software` 目录运行 `make`，将同一批产物中的 `build/instruction.mem`、`build/data.mem` 分别复制到 `system/system.srcs/sources_1/imports/instruction.mem`、`terminal_data.mem`。

如需批处理，在 Windows PowerShell 的工程根目录运行下面的命令，按实际 Vivado 安装目录替换路径。

```powershell
& 'F:/Xilinx/Vivado/2020.2/bin/vivado.bat' -mode batch -source system/build_myos_nes.tcl
```

布局布线和时序检查通过后，脚本在 `release/nes/` 生成 `MyOS_NROM.bit`、`MyOS_NROM.ltx` 和报告。两份 MEM 在同一次综合中初始化 BRAM。

## 加载与操作

在 Hardware Manager 烧录本轮生成的 bit，选同一次构建的 .ltx，刷新后确认出现 `hw_axi`。将 SW14 拨到 0，等待 DDR 就绪。在 Vivado Tcl Console 粘贴下面的命令，把两行分别替换为本机的 `.nes` 卡带路径和仓库内的 Tcl 脚本路径。

```tcl
set ::myos_nes_rom {F:/path/to/your-cartridge.nes}
source {F:/DigitalDesign/riscv-computer-system/software/mario/load_nes.tcl}
```

支持 iNES 1.0 Mapper 0、16 KiB 或 32 KiB PRG、8 KiB CHR 的卡带。提示 `NROM cartridge ready` 后，在桌面选 **MARIO**，按 Enter 直接进入。Esc/Q 返回桌面，再打开 TERMINAL 会创建空白新会话。卡带缺失时桌面顶部显示 `LOAD NES CARTRIDGE FIRST`。也可以从终端输入 `mario`。串口出现 `NES hardware` 即进入硬件路径。SW15 拨下用 PS/2 键盘，方向键或 WASD 移动，J/Z/空格为 A，K/X 为 B，Enter 开始，Esc/Q 退出。串口控制为短按脉冲。APU 音频从 J8 以单声道输出，可接有线耳机或有源音箱。 [Nexys A7 官方手册](https://digilent.com/reference/_media/reference/programmable-logic/nexys-a7/nexys-a7_rm.pdf#page=30)

卡带暂存于不缓存的 DDR 地址 `0x87e00000`，壁纸沿用原来的 DDR 地址。游戏硬件内部使用索引色双帧缓冲，输出 800×600，中央游戏画面为 512×480。断电或重新烧录后需重新加载卡带。旧位流仍可用原有软件模拟入口，软件版为静音。

## 来源

[fpganes](https://github.com/strigeus/fpganes) 固定在提交 `bb36b11b7ade5aa32f90a1fa55039cc6a37cb50a`，GPL-2.0。核心文件及许可在 `system/system.srcs/sources_1/new/nes_core/`。本工程调整了 Vivado 的源码和时序兼容性，只保留通用 NROM 地址映射，并增加 MyOS 板级接入。

自带 RTL 冒烟测试使用原创短程序，检查卡带加载、CPU 执行、手柄输入、双缓冲扫描输出、APU 样本和退出。实际验收时，进入关卡后试方向键和跳跃，听 J8 音频，再按 Esc 回终端并重新启动一次。

## 桌面入口软件更新

2026-12-17 已增加桌面 MARIO 入口。现有硬件 NROM 位流可使用串口加载新的两份 MEM。先关闭串口终端，把 SW14 从 0 拨到 1，在 PowerShell 执行下面的命令。

```powershell
Set-Location 'F:/DigitalDesign/riscv-computer-system/software'
python uart_load.py COM6 --imem ../system/system.srcs/sources_1/imports/instruction.mem --dmem ../system/system.srcs/sources_1/imports/terminal_data.mem
```

下载完成后将 SW14 拨回 0，COM6 按实际端口替换。刚烧录或断电后，先在 Vivado Tcl Console 加载壁纸资源，再按前面的卡带命令加载本机镜像。

```tcl
source {F:/DigitalDesign/riscv-computer-system/tools/boot/load.tcl}
```

上板检查可按“桌面 MARIO → Esc 回桌面 → 再次进入 MARIO → Esc 回桌面 → TERMINAL”操作。观察两个方向的切换是否闪出终端，再确认终端只有新提示符，按 Enter 或上箭头不会带回旧命令。构建与主机回归已通过，实板结果待确认。
