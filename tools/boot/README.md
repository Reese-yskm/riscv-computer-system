# MyOS 开场资源

结项版的烧录和开场演示入口见[上板步骤](../../README.md#上板)。同目录的 `MyOS_showcase.bit` 和 `.ltx` 用于复现早期展示版。

## 早期展示版

从 GitHub 拉取完整仓库，在 Vivado 2020.2 Hardware Manager 用 MyOS_showcase.bit 和同名 .ltx 烧录开发板。在已配置好展示版 FPGA 的 Hardware Manager 中选中设备，等待 DDR 就绪，回到普通终端，执行 `source {F:/DigitalDesign/riscv-computer-system/tools/boot/load.tcl}`。若使用解压包，请替换为解压后的 load.tcl 绝对路径，保留旁边的 pack 文件夹。此命令只加载资源，不执行烧录。当前固件首次检测到资源就绪后会自动播放静音开场和一轮动态壁纸。播完或按键进入图形桌面，进入时音乐停止。方向键选应用，Enter 打开。Terminal 每次打开一个新会话，终端 Esc 回桌面，桌面 Esc 重播壁纸。BTND 或 boot 重播完整开场。正常加载无需读卡器或 SD 卡。

若需复现早期展示版通过串口升级图形启动器和 type 的过程，见[对应版本的操作记录](../../README.md#使用现有位流更新图形启动器)。

## 资源生成

已有本机 pack 目录时可跳过。三个 bin 已随仓库提交，正常拉取后无需转换。更换素材时使用有使用权的原片生成。不要在播放中覆盖资源。脚本需要 Python、numpy、opencv-python、Pillow、imageio-ffmpeg 和 Consolas 字体。以仓库根目录为起点，向一个新目录生成，确认后将三个文件一起放到 tools/boot/pack。

```powershell
python -m pip install numpy opencv-python Pillow imageio-ffmpeg
python tools/boot/pack.py "你的约30秒60fps视频.mp4" tools/boot/pack-new
```

编码参数针对本次原片，要求正好得到 450 个视频帧。以 15 fps 输出，声音转为 44100 Hz 单声道有符号 16 位 PCM，首尾各做 50 ms 音量过渡。图像做固定位置有序抖动，RGB444 差分允许每通道最多 12 级的输入变化，连续小变化累积到超过阈值才更新。解码器对槽 0 和 1 分别保留上一幅图，首两帧为完整帧，因此循环重播不要求保留上一个周期的最后一帧。

| DDR 起点 | 内容 | 容量限制 |
| --- | --- | --- |
| 0x80000000 | frames.bin，开场和视频写入包，硬件读取 | 96 MiB，上方为 DDR 应用预留 |
| 0x87000000、0x87140000 | 轮流显示的两帧，按帧边界提交 | 每槽 0x140000 字节，与游戏分时复用 |
| 0x87C00000 | pcm.bin，仅 CPU 读取 | 2646016 字节，含尾部填充 |
| 0x87F00000 | index.bin，签名、长度和 510 个帧偏移 | 4096 字节 |
| 0x87F01000 | JTAG 字序探测 | 16 字节 |

## 接口与排查

- 0x00900044 写入包的 DDR 首地址（512 字节对齐）加槽号，读 bit0/1 为忙和错误，bit2/3/4 为声音队列满、运行、欠载，bit5 为 BTND。
- 0x00900048 每次写入两个样本，低半字先播放。0x0090004C 写 1 启动，写 0 静音并清队列。0x00900050 读取已消费的样本数。
- 脚本要求当前设备只有一个 JTAG AXI 核。若未发现，先确认 .bit 来自本次工程，刷新器件。读回不符时不要启动，检查 DDR Ready 和 JTAG 连接后重载。脚本抽样读回，不做整包逐字复读。
- 无声先检查 J8 和音箱。出现 audio underrun 表示 CPU 补充样本不及时。DMA or frame timeout 表示数据包或显示提交异常，返回终端后检查加载和 DDR 状态。画面有上下留边是为了保持 16:9 构图。
- 视频板级播放速率和实际 JTAG 加载时间需要在实验室测量。音频输出使用脉冲密度调制，保留原先的未知命令短音。

取消传输后重新执行同一个 source 命令即可从头加载。脚本使用 -force 重建同名 JTAG 事务，避免取消残留对象造成 Labtools 27-1991。
