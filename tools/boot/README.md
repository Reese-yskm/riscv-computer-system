# MyOS 开场资源

结项版的烧录和开场演示入口见[上板步骤](../../README.md#上板)。

## 资源生成

公开源码只提供转换和加载工具，不附带壁纸、音频或其编码数据。已有本机 `pack/` 目录且三个文件齐全时可跳过转换。请自行准备有权使用的约 30 秒、60 fps 本地视频；素材来源和演示署名见[素材说明](../../docs/media-sources.md)。Wallpaper Engine 订阅或署名不代表获准公开转发素材。

不要在播放中覆盖资源。脚本需要 Python、numpy、opencv-python、Pillow、imageio-ffmpeg 和 Consolas 字体；也可用 `--font` 指定本机另一款适用字体。以仓库根目录为起点执行，输出目录必须尚无 `index.bin`。

```powershell
python -m pip install numpy opencv-python Pillow imageio-ffmpeg
python tools/boot/pack.py "D:/你的本地素材/约30秒60fps视频.mp4" tools/boot/pack
```

生成后应同时得到 `tools/boot/pack/frames.bin`、`pcm.bin`、`index.bin`。三个文件必须来自同一轮转换，不能混用。`pack/` 已列入 `.gitignore`，保留本地使用，不提交 Git 或上传到公开 Release。

如 `pack/` 已有旧文件，需要更换素材时，先向新的 `tools/boot/pack-new` 目录生成；备份旧包并停止播放后，再将新包的三个文件一起复制到 `pack/`。无需更换壁纸时，不要重新转换。

在 Vivado Hardware Manager 连接已烧录设备并刷新，确认出现 `hw_axi` 后，在 **Vivado Tcl Console** 执行下列命令，将路径替换为本机仓库位置。它不应在 PowerShell 中执行。

```tcl
source {D:/riscv-computer-system/tools/boot/load.tcl}
```

等待 `MyOS ready`，再按 BTND 或在终端输入 `boot` 重播。断电或重新配置 FPGA 后需重新加载；本地媒体文件仍保留，不用每次重新转换。原 `SHA256SUMS` 中媒体包的校验值仅记录旧展示素材；自备视频生成的包应有不同哈希，不按旧媒体包哈希验收。

加载器要求正好得到 450 个视频帧。以 15 fps 输出，声音转为 44100 Hz 单声道有符号 16 位 PCM，首尾各做 50 ms 音量过渡。图像做固定位置有序抖动，RGB444 差分允许每通道最多 12 级的输入变化，连续小变化累积到超过阈值才更新。解码器对槽 0 和 1 分别保留上一幅图，首两帧为完整帧，因此循环重播不要求保留上一个周期的最后一帧。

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
- 脚本要求当前设备只有一个 JTAG AXI 核。若未发现，先确认 .bit 来自当前工程，刷新器件。读回不符时不要启动，检查 DDR Ready 和 JTAG 连接后重载。脚本抽样读回，不做整包逐字复读。
- 无声先检查 J8 和音箱。出现 audio underrun 表示 CPU 补充样本不及时。DMA or frame timeout 表示数据包或显示提交异常，返回终端后检查加载和 DDR 状态。画面有上下留边是为了保持 16:9 构图。
- 视频板级播放速率和实际 JTAG 加载时间需要在实验室测量。音频输出使用脉冲密度调制，保留原先的未知命令短音。

取消传输后重新执行同一个 source 命令即可从头加载。脚本使用 -force 重建同名 JTAG 事务，避免取消残留对象造成 Labtools 27-1991。
