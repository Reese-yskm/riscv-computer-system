# 参考源码来源

仓库：https://github.com/BryanHeBY/NJU_DigitalDesignProject

固定提交：`a94a009fa5b66c69a4772b3246045eef2e10517c`

保留此目录原文用于核对；实际构建使用 ../apps 的适配版本和 ../assets/font_az.c 公共字模。原作者标注及 Dhrystone 原始版权说明保留，不将本移植标注为原创算法。上游未在仓库根目录提供统一 LICENSE，本目录不补造授权声明。

- `game.c`：`am_kernel/myterm/src/typing-game/game.c`；SHA256 `69a7f561df1131d4f1d0aa94d5f84e03b0b679bb71e638e834990ad36609ba1f`。
- `font.c`：`am_kernel/myterm/src/typing-game/font.c`；SHA256 `a0c68e6a4f86b9c176f7ebbaa311f84691f4ea151ea046541bc474375d367cec`。
- `dry.c`：`am_kernel/myterm/src/dry.c`；SHA256 `dcf32274719679ab7488b94d4df1d5d8f2006f61c03337180adfec6341422c09`。

## 平台接口来源

`../include/am.h`、`amdev.h`、`arch/riscv.h` 与 klib 接口声明来自开发者提供的 `am_nexys_a7/build/abstract-machine`（ics2026 PA 接口）。原目录中的 klib 实现含待实现函数，本项目未将这些占位实现作为可用库导入，而是在 `../klib/` 实现本次应用所需部分。

键盘 FIFO 和 64 位微秒读取的基础适配取自开发者提供的 `am_nexys_a7/platform/am/src/platform/nexysa7/ioe.c`；本次扩展完整 Set 2 主键／扩展键映射、串口输入、GPU 与设备配置查询。

## 本板适配差异

- 游戏：将独立入口改为可返回的 `am_typing_game()`；保留原下落字母、三档速度、命中反弹、漏字和误击机制。重置重复进入状态；添加像素 HUD，并在反弹时裁剪字母，避免覆盖统计栏；改用 64 位时间差；统计变化时才更新串口文字。
- 原 FPGA 图形开关改为本项目 `am-graphics.h` 扩展；绘图仍通过标准 `AM_GPU_FBDRAW`，应用不包含板级 MMIO 地址。此扩展不是标准 AM 接口，其他平台需提供对应实现。
- 字模：原 A～Z 位图移入公共 assets，改为只读字节数组；HUD 另外实现数字和冒号。
- Dhrystone：保留原运算和正确性检查，允许命令传入次数，重置每次分配位置和检查状态，使用 64 位微秒计时，输出原始吞吐量；不沿用参考工程 Marks 换算。
- 保留未修改原文及 SHA256，便于查阅本次移植与上游的区别。
