Source: https://github.com/NJU-ProjectN/am-kernels
Local commit: c4088239e2425ffcb3cccd0fd603872d6c745fbb
Path: kernels/litenes/src
Upstream derives from https://github.com/yaglo/mynes. AM license is copied separately and does not grant rights to Nintendo game assets.
Changes: DDR application ABI, platform lifecycle and input, indexed framebuffer, packed pattern table, reduced CPU RAM, 6502 cycle counter correction, PPU bounds and sprite-hit checks. The build links the ROM array directly from the local teaching checkout via ROM_SOURCE. The ROM source and built ROM-bearing binaries are not part of the tracked project.
