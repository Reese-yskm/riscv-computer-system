# 许可范围

## 本项目原创代码

Copyright (c) 2026 王旭睿、张博宁及其他相应贡献者。

本仓库中由项目贡献者自行编写且有权授权的代码和配套技术文档，除文件内另有说明外，以 GNU General Public License version 2（`GPL-2.0-only`）提供，全文见 [LICENSE](LICENSE)。项目的硬件 NES 集成采用 GPL-2.0 核心，因此原创集成代码按兼容的同一版本发布。

这项授权只覆盖贡献者有权授权的部分。第三方代码、课程参考代码、字体、厂商 IP 和影音素材不因出现在仓库内而自动更换许可。

## 第三方组件

- `system/system.srcs/sources_1/new/nes_core/` 保留 fpganes 的版权标注和 GPL-2.0 许可；原始来源、固定提交和本板修改见 [NROM 说明](software/mario/README-NROM.md#来源)。
- AbstractMachine、LiteNES、打字游戏、Dhrystone 等逐项见 [第三方清单](THIRD_PARTY_NOTICES.md)。复制到某个模块的许可证不自动覆盖另一个来源的代码。
- Ubuntu Mono 字模采用原有 Ubuntu Font Licence，不能改挂 GPL。许可在 `system/system.srcs/sources_1/imports/lab11/ascii_font.LICENSE`。
- AMD/Xilinx、Digilent 等厂商代码、生成文件和 IP 按其文件头与产品许可处理；本项目不授予厂商软件或 IP 的额外分发权。
- 对来源已记录但尚缺明确再分发许可的课程参考文件，暂不声称已获得开源授权；公开发布前应补充依据、替换实现或从公开交付中排除。

## 位流、固件和构建

公开分发包含 GPL 组件的集成位流或固件时，本项目按配套提供对应版本完整可修改源码、构建脚本、工具版本和修改说明的方式交付。第三方字体及厂商 IP 的独立条件同时保留。公开前需要核对每个预编译包确实有对应源码，不能用本声明替代检查。

## 媒体、ROM 与示例素材

本代码许可不覆盖 Nintendo 游戏 ROM、商业游戏素材、Wallpaper Engine 壁纸、原视频、背景音乐、演示录像中的第三方画面或相应编码资源包。具体来源和本地使用方法见 [素材说明](docs/media-sources.md)。署名是来源说明，不构成权利人的转载许可。

请保留原作者标注和许可证，并按实际发布的组件履行相应要求。当前文档记录许可选择与范围，不代表所有第三方项目的授权核对已经完成。
