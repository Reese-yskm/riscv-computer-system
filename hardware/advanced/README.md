# AXI、DDR2 与 DDR 显存

当前完成 AXI 外设、MIG DDR2、800×600 DDR 三帧显示和 I/D Cache。仍从 BRAM 启动，支持随后跳入 DDR 执行代码；程序仍从 BRAM 启动；最新软件镜像的 AM 绘图已接入 DDR 后端。

参考来源：老师提供的陈璐学姐 `student-board-design-min`，采用其 MIG 存储器/引脚配置和双主机、乒乓行缓存思路；CPU、桥接与显示控制 RTL 按本项目 RV32IM 重新实现。未使用旧 RV64 CPU 或 Mapping 地址偏移器。

## 文件组织

- `ddr_fabric/ddr_fabric.bd`：实际接入工程的 DDR Block Design，含 MIG、AXI Interconnect、时钟转换与 UI 域复位。
- `nexysa7_ddr2.prj`：参考包的 MT47H64M16HR-25E、16 位、128 MiB DDR2 配置；只调整生成模块名。
- `create_ddr_fabric.tcl`：初始子系统创建脚本。
- `rebuild_project.tcl`：通过 Vivado API 重建工程的辅助脚本，不运行综合。普通使用直接打开 `system/system.xpr`，无需运行重建脚本。
- `run_tests.ps1`：两项针对性 XSim 自检，仅做仿真。
- 新 RTL 在 `system/system.srcs/sources_1/new/`：`local_to_axi`、`axi_to_local`、`soc_axi_bridge`、`ddr_video`、`reset_release` 和 BD wrapper。
- `software/ddr_video.h`、`software/cache.h`：提供软件接口；DDR 多帧已经由 AM 平台层使用。

## 总线与时钟

CPU 从 64 KiB 指令 BRAM 启动，数据 BRAM 仍为 128 KiB。BRAM 取指经透明路由；DDR 取指经独立 I-Cache。CPU/加载器的数据请求通过单拍 AXI64 主机进入路由；32 位数据按地址 bit2 选择上下半通道。原外设通过从接口桥接回现有握手总线，保留所有原寄存器地址。

`0x80000000..0x86ffffff` 为可缓存 DDR，`0x87000000..0x87ffffff` 为不可缓存 DDR 数据区（显存/共享缓冲）；没有两套地址映射到同一物理区域的别名。MIG 校准完成前，该窗口返回错误，BRAM 和普通外设继续工作。CPU 单笔在途；AW/W 独立握手，响应保持到接收；模式切换时排空旧主机响应，避免交给新主机。

CPU 为 50 MHz，DDR 显示为 40 MHz，MIG 输入为 200 MHz；MIG UI 时钟由 IP 输出，约 81.25 MHz。DDR 互连的两个输入分别通过 AXI Clock Converter 跨域，UI 域复位由 MIG 状态和 Processor System Reset 产生。CPU/扫描域各自同步释放复位。

## 显示格式和寄存器

旧 640×480 字符/16 色图形模式保持为上电默认。新模式为 800×600、40 MHz 像素时钟，行总长 1056，帧总长 628，约 60.32 Hz，同步正极性。VGA 接口仍为 RGB444，提供 4096 种可同时使用的颜色。

DDR 像素以小端 16 位 `0RGB` 保存，低 12 位为 RGB444。每行有效 1600 字节，固定跨度 **2048 字节**，600 行保留约 1.172 MiB 地址空间。每行发出一个 AXI64、200 拍 INCR burst，不跨 4 KiB。两块 200×64 行缓存共约 3.125 KiB，提前一行读取；总线出错或整行未及时完成时该行变黑，不输出旧行数据。

| 地址 | 用途 |
| --- | --- |
| `0x00900000` | 读最近提交的 enable；写 0/1 提交关闭/开启，下一帧边界应用 |
| `0x00900004` | 只读宽度 800 |
| `0x00900008` | 只读高度 600 |
| `0x0090000c` | 只读行跨度 2048 |
| `0x00900010` | 读写待提交显存基址，必须 2048 字节对齐 |
| `0x00900014` | 状态：bit0 校准完成，bit1 配置在途，bit2 已开启，bit3 当前帧 underrun/读错误 |
| `0x00900018` | 只读新扫描器帧计数，即使显示关闭仍计数 |

先填好 DDR 帧，写基址，再写 enable=1。等待 pending=0 且 active=1 后新画面生效。写 enable=0 并等待 active=0 返回旧显示。模式切换时显示器可能短暂重新锁定。

配置使用跨时钟请求/确认握手，pending 时不能提交下一份配置；配置快照在确认前保持稳定。每帧错误状态清零。提供三个独立帧槽，软件选择槽并提交；控制器在帧边界更新前台指针。当前没有自动绘图管理器或自动循环播放，软件负责选择空闲后台帧。

## 当前验证边界

详见仓库说明书的本轮记录。已做自定义 AXI 与显示行为自检及 Vivado BD 校验；未运行综合、实现或 bitstream 生成，未重新编译软件，没有 push。仿真中的内存模型不代表验证了真实 DDR PHY、引脚电气、校准和板级时序。

I/D Cache 和 DDR 取指已接入并有集成自检；CSR、trap、中断、QSPI/Flash 启动属于后续步骤，当前均未实现。AM 目前继续使用旧 GPU 接口；新 DDR 显示不会自动改变 `type` 游戏的分辨率或颜色。

运行针对性测试：

```powershell
./hardware/advanced/run_tests.ps1
```

本轮不应直接使用仓库旧 bitstream 判断新增功能；后续需重新综合、实现、生成 bitstream 后再进行 DDR 上板验证。


## DDR 三帧显示

默认槽 0/1/2 基址为 `0x87000000`、`0x87140000`、`0x87280000`，均位于不可缓存高区。每槽间距 0x140000（1.25 MiB），实际行跨度空间为 0x12c000（600×2048）；三槽共预留 3.75 MiB，未占用片上整帧缓存。

| 新寄存器偏移 | 含义 |
| --- | --- |
| `+0x20` / `+0x24` | 槽 1 / 槽 2 基址；槽 0 仍使用 `+0x10` |
| `+0x28` | 待提交槽，0/1/2 |
| `+0x2c` | 写 1 提交换帧，需已开启显示且无在途配置 |
| `+0x30` / `+0x34` | 已确认前台基址 / 槽号 |
| `+0x38` | 已确认的配置提交序号（开启、关闭和换帧都会推进） |
| `+0x3c` / `+0x40` | 只读：每帧跨度空间 0x12c000 / 槽数 3 |

操作：在槽 0 准备首帧，调用 `ddr_video_configure(DDR_VIDEO_DEFAULT_FB, 1)` 并等待 pending=0、active=1；在未显示/未提交的另一个槽绘制完整画面，再调用 `ddr_video_present(slot)`。返回 1 只表示已发请求，必须等待 pending=0 并查询前台槽后才能回收原前台。三槽可以作为前台、等待显示、后台绘制三个角色；同一时刻只允许一笔提交，禁止覆盖在途提交。

只读行缓存提前一行通过 AXI64 burst 获取像素；每笔请求记录所属帧，跨帧才返回的旧行不能被标记成新帧有效行。换帧不会把旧行缓存当作新显存内容。VGA 仍输出 RGB444，共 4096 色；刷新约 60.32 Hz 不等于 CPU 可以每秒重绘 60 张全屏图片。

## I-Cache / D-Cache

两者均为 **4 KiB、128 行、32 字节行、直接映射、阻塞式单笔在途**。数据 RAM 为 512×64 位同步存储，每次一个 64 位写端口；四拍 burst 读完整行后，再用四个时钟逐拍写入缓存，避免整行并行写导致大批寄存器。

- I-Cache：DDR 取指可缓存；BRAM 和非法/MMIO 地址走独立路由，取指不会读 UART 等有副作用的寄存器。关闭 I-Cache 后 DDR 按单个 32 位指令读取。
- D-Cache：DDR 低 112 MiB 可缓存；BRAM、全部 MMIO、高 16 MiB DDR 不缓存。读 miss 分配；store 写直达、写不分配，写命中在 DDR 返回成功后更新缓存。无脏行、无异步写缓冲，普通 `FENCE` 依赖本 CPU 既有的严格完成顺序。
- 三个 CPU 域 DDR 主机（未缓存路径、D-Cache、I-Cache）按事务轮转，锁定到 B 或 RLAST。它们以 ID=0 共享原 BD CPU 入口，VGA 继续作为 BD 中独立的另一个主机。
- refill 读取失败不会安装有效行；失效操作不会撤销 AXI，在途旧行会排空且禁止重新置有效。CPU 复位/进入加载器时旧取指响应被排空，不会交给新启动的 CPU。
- `FENCE.I` 已支持：先等待较老 store 确认，再失效 I-Cache、冲刷流水线并从下一条指令重新取指。写入/修改 DDR 指令后必须执行。
- 软件复位/加载模式切换会使 Cache 失效；统计值只在系统复位时清零。DMA/外部设备未来写入可缓存数据区后需失效 D-Cache；写直达无需 clean 脏行。当前 VGA 只读，不会写 CPU 数据。

Cache 控制基址 `0x00a00000`：

| 偏移 | 功能 |
| --- | --- |
| `+0x00` | bit0 D-Cache、bit1 I-Cache 使能，复位为 3；写配置会使两者失效 |
| `+0x04` | 写 bit0 失效 D-Cache、bit1 失效 I-Cache；指令修改仍应使用 FENCE.I 冲刷 CPU 预取 |
| `+0x08` | bit0 D busy、bit1 I busy |
| `+0x10/+0x14` | D hit/miss，包含可缓存 store 的查询；写 miss 不分配 |
| `+0x18/+0x1c` | I hit/miss |
| `+0x20/+0x24/+0x28` | D 容量 4096 / I 容量 4096 / 行大小 32 |

现有 linker、程序镜像和串口加载协议仍采用原 BRAM 区域，未自动将全部软件搬到 DDR。可由 BRAM 程序等待 DDR ready、复制正确的代码/数据到 DDR、执行 FENCE.I，再调用 DDR 入口；本轮 CPU 自检已验证该闭环。现有 `bench` 仍在 BRAM 执行，不能把新增 Cache 当成当前分数已提高的证据。

## 实际板级预算和验证边界

目标仍是 Nexys A7-100T、CPU 50 MHz、像素 40 MHz、板载 16 位/128 MiB DDR2，未提高 CPU 主频或假设额外内存。三帧放在 DDR，缓存数据总计只有 8 KiB、tag 约 640 B，行缓存数据约 3.125 KiB。按现有逻辑容量估算，指令/数据 BRAM、旧 150 KiB 索引显存、字符/字模、新 Cache/行缓存合计约 376 KiB；**该数值不是 Vivado 的 BRAM 利用率报告**，尚需加上 MIG/AXI FIFO、端口宽度取整及实现开销。

800×600、每像素 2 字节、约 60.32 Hz，扫描读取约 57.9 MB/s。MIG UI 的 64 位 AXI 理论带宽约 650 MB/s，有名义带宽余量，但仲裁、刷新和物理实现会降低实际吞吐。未执行综合/布局布线，因此不宣称已满足所有时序、BRAM 推断和真实 DDR 校准。

本轮新增自检：Cache 85 项、DDR 执行及自修改/FENCE.I 10 项、取指取消 4 项、三帧显示 1986336 项，均 PASS；原 CPU 回归 5434 项和原系统回归 32 项也通过。三帧测试核对三张不同颜色整帧、可见区提交后延迟到帧边界生效、前台查询和禁用返回。测试使用 AXI 内存模型，不代替 DDR PHY/板级验证。完整默认 DDR 顶层也已完成仿真展开。

本轮仍未重新编译软件、未更新两份 mem、未综合/实现/生成 bitstream、未提交或 push。该硬件接入阶段之后，AM DDR 驱动已完成，软件镜像已于 2026-12-12 更新；当前状态见根目录说明书。


## AM 软件接入的后续更新

AM 平台源码现已使用这些三帧接口，采用两个后台镜像更新、确认后修补旧前台的增量同步方案；`type` 可按 800×600 绘制并在退出时确认关闭 DDR 显示。接口、软件测试和当前镜像状态见 [AM 说明](../../software/am/README.md)。这是软件源码更新，未改变本页硬件实板验证边界。


### 最新固件交付

2026-12-12 已重新构建 AM DDR 软件并成对更新工程 mem，主机回归及工程/IP 检查通过。未运行硬件综合、实现或生成位流，下一步由用户执行，详见根目录说明书。


## 时钟输入与布局修复（2026-12-12）

实测首次实现停在 place_design：两个 Clocking Wizard 对同一 CLK100MHZ 输入各自插入 IBUF。顶层已改为唯一 IBUF + BUFG，共用缓冲后的 100 MHz；clk_wiz_sys 与 clk_wiz_ddr 均配置 No_buffer。CPU 50 MHz、DDR 参考 200 MHz、VGA 40 MHz 保持不变。CDC XDC 已去掉 Vivado 2020.2 不支持的 if 控制语句，保留同步首级 false path、配置总线 max delay 和 Gray 计数器 max delay/bus skew。

重新打开 system/system.xpr 后，在 Tcl Console 执行以下命令，重新生成两个时钟 IP 的输出文件并复位旧 OOC/综合结果，再运行综合和实现：

```tcl
source F:/DigitalDesign/riscv-computer-system/hardware/advanced/refresh_clock_ips.tcl
```

路径不同的同伴请使用自己仓库中同名脚本的绝对路径。该脚本本身不会启动综合或实现。两份软件 mem 本次没有变化，无需重新编译软件；需要重新生成匹配时钟结构的位流。


本次修复验证结果：在独立工程副本中重新生成并综合两个 Clocking Wizard，再完成顶层综合、opt_design 和 place_design；顶层综合与布局均为 0 Error / 0 Critical Warning。读取最终布局检查点确认 CLK100MHZ 位于 E3、IOSTANDARD=LVCMOS33，板载时钟仅保留 u_board_clk_ibuf 一只输入缓冲，两个 IP 内不再存在 clkin1_ibufg。CDC 配置/Gray 总线端点存在，XDC 不再出现 if 不支持和路径切分严重警告。

布局后资源为 LUT 17598/63400（27.76%）、FF 13985/126800（11.03%）、BRAM 102/135（75.56%）。布线前 setup WNS=+0.845 ns；此时仍有 hold 违例，不能视为最终时序通过，需要后续布线完成后检查 Setup/Hold/DRC。本次未运行 route_design、未生成新 bit、未 push。原文件备份位于 D:/Codex/tmp/pre-clock-placement-fix-20261212-185054。
