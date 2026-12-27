# 第三方来源与许可

本表区分原创适配、上游实现和媒体素材。上游提交与已有版权标注继续保留，不把上游算法或素材标成小组原创。

| 组件 | 本地位置与来源 | 许可及发布状态 |
| --- | --- | --- |
| FPGA NES 核心 | `system/system.srcs/sources_1/new/nes_core/`；[strigeus/fpganes](https://github.com/strigeus/fpganes)，固定提交 `bb36b11b7ade5aa32f90a1fa55039cc6a37cb50a` | GPL-2.0；保留该目录 `LICENSE` 及 Ludvig Strigeus 原版权标注。本项目的 NROM、时钟与板级适配见 [修改说明](software/mario/README-NROM.md#来源) |
| AbstractMachine 接口 | `software/am/include/`、平台适配；来源路径见 [AM 来源记录](software/am/upstream/PROVENANCE.md) | 已保存的 [AM 许可](software/mario/upstream/AM-LICENSE) 为 MIT 风格，原权利人为 Yanyan Jiang、Zihao Yu；须逐文件核对其与该上游的对应关系，不据此为其他来源的游戏或库授权 |
| 旧 LiteNES 软件模拟器 | `software/mario/core/`；[NJU-ProjectN/am-kernels](https://github.com/NJU-ProjectN/am-kernels)，固定提交 `c4088239e2425ffcb3cccd0fd603872d6c745fbb`，其上游含 [yaglo/mynes](https://github.com/yaglo/mynes) | 来源与修改已记于 [PROVENANCE.md](software/mario/upstream/PROVENANCE.md)；旧链路的逐文件许可仍需核对，不能仅凭旁边的 AM-LICENSE 推定全部获得 MIT 授权；本地 ROM 源及含 ROM 构建产物不公开 |
| 打字游戏与 A–Z 字模 | `software/am/apps/typing/`、`software/am/assets/font_az.c` 与 `software/am/upstream/` 参考原文；[BryanHeBY/NJU_DigitalDesignProject](https://github.com/BryanHeBY/NJU_DigitalDesignProject)，固定提交 `a94a009fa5b66c69a4772b3246045eef2e10517c` | 已保留来源、原文与修改说明；原记录指出上游缺少统一 LICENSE，需确认适用的原始授权或排除/替换后再公开 |
| Dhrystone | `software/am/apps/dhrystone/dry.c`、`software/am/upstream/dry.c` | 保留 Reinhold P. Weicker、Steven Pemberton 等原标注；本次不把来源记录等同于新的授权，发布前核对具体移植文件的分发条件 |
| 字符终端字模 | `system/system.srcs/sources_1/imports/lab11/ascii_font.mem` | Ubuntu Mono Regular 的 9×16 位图适配；Canonical Ltd.；按旁边的 [Ubuntu Font Licence](system/system.srcs/sources_1/imports/lab11/ascii_font.LICENSE) 提供，保留字体许可 |
| DDR / MIG 参考与厂商 IP | `hardware/advanced/`、Vivado 工程中的相关 IP/生成内容 | [已有来源说明](hardware/advanced/README.md)记录课程提供的 MIG/引脚与显示思路参考；参考材料的授权范围和厂商 IP 分发条件需分别核对，不套用本项目 GPL 授权 |
| 壁纸与原视频音轨 | 仅本地使用；公开源码不附带视频、PCM 或帧包 | 见 [素材来源](docs/media-sources.md)，保留原权利人权利，不纳入本项目代码许可 |
| NES 卡带 | 用户本地 `.nes` 或旧软件构建所需的本地 ROM 源 | 不在仓库、公开 Release 或下载脚本中分发；用户自行准备有权使用的卡带 |

许可证文件、来源链接和固定提交应随相应源码一起保留。GitHub 上可访问、提供教学用途或注明原作者，均不能单独替代明确的再分发授权。
