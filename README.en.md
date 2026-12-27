# MyOS · A RISC-V Computer on the Nexys A7

**Nexys A7-100T · RV32IM · Vivado 2020.2**

MyOS brings a five-stage CPU and a graphical desktop together on a single FPGA. The FPGA handles instruction fetch, memory access, display, audio and input. The terminal and tilt maze run directly on the board. Load a local media pack to play the opening animation and animated wallpaper and enter the desktop. Load a local NROM cartridge to launch the hardware NES from the desktop.

[中文](README.md) · [Run on the board](#run-on-the-board) · [Features and design](#features-and-design) · [Build from source](#build-from-source) · [Simulation and verification](#simulation-and-verification) · [Project structure](#project-structure) · [Authors and credits](#authors-and-credits)

| MyOS opening animation | Animated wallpaper |
| :---: | :---: |
| ![The MyOS logo and both authors’ signatures against falling code](docs/assets/myos-boot.png) | ![Erii Uesugi overlooking the city at sunset, with black bars above and below](docs/assets/myos-wallpaper.png) |

*Both images come from photographs of the board demonstration. AI was used to correct perspective and crop the photos, redrawing some details in the process.*

The demo wallpaper, “The World Is Gentle — Erii Uesugi from Dragon Raja” (《世界很温柔 —〈龙族〉上杉绘梨衣》), was uploaded to the Wallpaper Engine Workshop by **志云**. According to the uploader, the visuals come from an official animated wallpaper released by *Dragon Raja: Cassell’s Gate* (《龙族：卡塞尔之门》). The soundtrack uses an excerpt from the instrumental version of 《最后的旅行》 (The Last Journey). [Workshop item](https://steamcommunity.com/sharedfiles/filedetails/?id=3314492008) · [Media credits](docs/media-sources.md)

## Features and design

| Feature | Implementation and design choices |
| --- | --- |
| RV32IM CPU | The five-stage pipeline runs at 50 MHz and handles data dependencies through forwarding and stalls. The instruction and data caches each hold 4 KiB. Performance counters track cycles spent waiting for memory, multiplication and division. |
| DDR and display | An AXI interconnect connects the CPU and display logic to 128 MiB of DDR2. The VGA controller scans out 800×600 RGB444 images from line buffers. It switches frame buffers at frame boundaries to avoid showing partially drawn frames. |
| Animated wallpaper | The PC encodes frame differences separately for each of two frame buffers. JTAG loads the resulting packets into DDR. Hardware applies the updates while the CPU feeds PCM samples to the audio queue. The opening lasts about 4 seconds and the wallpaper about 30 seconds. |
| Graphical desktop | Use the arrow keys to select an app and Enter to open it. When an app exits, MyOS prepares the desktop before switching the display. Each new terminal session starts with an empty input line and command history. |
| Tilt maze | The ADXL362 measures tilt. Software handles collisions, friction and rebounds. Random maps come in three difficulty levels. Race on the same map against a cyan ghost that replays the fastest completed run. In Easy mode with the dynamic view, the CPU renders a 320×180 scene and hardware scales it to 640×360. The HUD stays at full resolution. |
| Hardware NES | A compatible CPU core, PPU and APU on the FPGA run the game. The RV32IM firmware manages cartridge loading, input and exit. |
| Terminal and AM | The color terminal supports completion, command history, expression evaluation and serial input. AM provides a typing game and the Dhrystone benchmark. Both boot images can be updated over the serial port. |

## Run on the board

**Quick start** · Use the Easy build used for the final demonstration. It includes the firmware. Download [MyOS_NexysA7_100T.bit](release/maze-easy/MyOS_NexysA7_100T.bit) and [MyOS_NexysA7_100T.ltx](release/maze-easy/MyOS_NexysA7_100T.ltx) from the same directory. Verify them against the [SHA-256 checksums](release/maze-easy/SHA256SUMS).

1. Connect USB-JTAG, a VGA display and a PS/2 keyboard. For audio, connect headphones or powered speakers to J8. Set SW14 and SW15 to 0.
2. In Vivado 2020.2 Hardware Manager, choose Open Target → Auto Connect → Program Device. Select the bitstream and matching probes file above.
3. At the `MyOS >` prompt, enter `about` to check DDR status. Enter `maze`, choose a difficulty and a rule set, then lay the board flat for calibration. Tilt the board to move the ball.

**Graphical desktop** · On first use, [load the media pack](#opening-animation-and-animated-wallpaper) as described below. The desktop appears when the opening finishes or you press a key to skip it. Once the pack is loaded, press Esc in the terminal to return to the desktop.

![MyOS graphical launcher design preview](docs/assets/myos-launcher.png)

*Early design preview of the graphical launcher. The final build also includes MARIO. Use the arrow keys to select an app and press Enter to open it.*

| App | Controls |
| --- | --- |
| ABOUT | View platform details, DDR status and uptime |
| TILT MAZE | V switches views, R restarts on the same map, N generates a new map and Esc returns to the desktop |
| TYPING | The desktop starts the game at medium speed. Enter `type` in the terminal to choose a speed |
| TERMINAL | Use `ls -l` to list commands, `eval (2+3)*4` to evaluate an expression, Ctrl+L to clear the screen and Esc to return to the desktop |
| MARIO | Load a local cartridge first. Press Enter to start, arrow keys to move, J to jump, K to run and Esc to exit |

### Opening animation and animated wallpaper

Run the following commands in PowerShell from the repository root. Use a local video with audio, approximately 30 seconds long at 60 fps. Replace the example path with your own. Skip conversion if you already have a complete media pack.

~~~powershell
python -m pip install numpy opencv-python Pillow imageio-ffmpeg
python tools/boot/pack.py "D:/media/wallpaper.mp4" tools/boot/pack
~~~

Refresh the device in Hardware Manager and check that `hw_axi` appears. Run the following command in the Vivado Tcl Console, substituting your repository path.

~~~tcl
source {D:/riscv-computer-system/tools/boot/load.tcl}
~~~

Wait for `MyOS ready`. Press BTND to replay the opening, any key to enter the desktop early, or Esc on the desktop to replay the wallpaper. Reload the media pack after power loss or FPGA reconfiguration. [Media tools](tools/boot/README.md)

### Local NES cartridge

After programming the FPGA, select and refresh the device in Hardware Manager. Check that `hw_axi` appears. Run the following commands in the **Vivado Tcl Console**, replacing the cartridge and repository paths with your local paths.

~~~tcl
set ::myos_nes_rom {D:/path/to/your-cartridge.nes}
source {D:/path/to/riscv-computer-system/software/mario/load_nes.tcl}
~~~

When `NROM cartridge ready` appears, select MARIO on the desktop or enter `mario` in the terminal. Press Enter to start, arrow keys or WASD to move, J, Z or Space to jump, K or X to run and Esc or Q to exit. Supported cartridges use iNES 1.0 Mapper 0 with 16 or 32 KiB of PRG, 8 KiB of CHR and no trainer. Reload DDR resources after power loss or FPGA reconfiguration. [NROM setup guide](software/mario/README-NROM.md)

## Build from source

Run these commands from the repository root in WSL or Linux. The default toolchain prefix is `riscv64-unknown-elf-` and the target is RV32IM/ILP32.

~~~bash
make -C software check
make -C software
cp software/build/instruction.mem system/system.srcs/sources_1/imports/instruction.mem
cp software/build/data.mem system/system.srcs/sources_1/imports/terminal_data.mem
~~~

On Windows, open the [Vivado project](system/system.xpr) with `system_top` as the top-level module. Alternatively, run the following batch build from the repository root. Adjust the Vivado path for your installation.

~~~powershell
$env:MYOS_BITSTREAM_OUTPUT = 'release/local-build'
& 'F:/Xilinx/Vivado/2020.2/bin/vivado.bat' -mode batch -source system/build_myos_nes.tcl
~~~

The build writes the bitstream, debug probes and reports to `release/local-build/`. [Firmware and bitstream manifest](software/firmware_manifest.json)

## Serial port

Open PowerShell in the repository root, install pyserial and list available ports. Replace COM6 below with your port.

~~~powershell
python -m pip install pyserial
python -m serial.tools.list_ports
~~~

**Terminal** · Set SW14 to 0 and SW15 to 1. Use 115200 baud, 8O1 and no flow control. Press Ctrl+X to exit the terminal on the PC.

~~~powershell
python -m serial.tools.miniterm COM6 115200 --parity O --eol CRLF --raw --exit-char 24
~~~

**Firmware update** · Close the terminal using the serial port and move SW14 from 0 to 1. The loader uses 921600 baud and 8O1. Return SW14 to 0 when the transfer finishes.

~~~powershell
cd software
python uart_load.py COM6 --imem ../system/system.srcs/sources_1/imports/instruction.mem --dmem ../system/system.srcs/sources_1/imports/terminal_data.mem
~~~

Changes to RTL, character ROM or IP require a new bitstream. [Serial port and firmware guide](software/README.md)

## Simulation and verification

The Vivado implementation report for the final build shows +1.316 ns of setup slack, +0.019 ns of hold slack, zero routing errors and 134 of 135 BRAM tiles in use. VGA refreshes at about 60.32 Hz. Game frame rates have yet to be measured separately. [Implementation report](release/maze-easy/README.md) · [Simulation commands and pass criteria](docs/simulation.md)

## Project structure

The tree below shows the main directories and entry points. The hardware top level is `system_top.v`. Firmware starts in `startup.S` and then calls `main.c`.

~~~text
riscv-computer-system/
├── system/
│   ├── system.xpr                    Vivado project
│   ├── build_myos_nes.tcl            Synthesis, implementation and bitstream generation
│   └── system.srcs/
│       ├── sources_1/
│       │   ├── new/                  RTL source
│       │   │   ├── system_top.v      Board-level top module
│       │   │   ├── cpu_core.v        Five-stage pipeline
│       │   │   ├── ddr_video.v       Framebuffer scanout and line buffers
│       │   │   ├── boot_player.v     Delta frames and audio playback
│       │   │   ├── nes_hardware.v    NES board interface
│       │   │   └── nes_core/         6502-compatible core, PPU and APU
│       │   └── imports/              Boot images and character bitmaps
│       ├── constrs_1/                Pin and timing constraints
│       └── sim_1/new/                RTL testbenches
├── software/
│   ├── Makefile                      RV32IM firmware build
│   ├── startup.S                     Startup and stack initialization
│   ├── main.c                        Main loop
│   ├── shell.c                       Terminal commands
│   ├── boot.c                        Opening and desktop transitions
│   ├── launcher.c                    Graphical menu
│   ├── maze.c                        Maps, physics and racing
│   ├── maze_view.h                   Maze projection and rendering
│   ├── mario.c                       Cartridge, controller and exit handling
│   ├── mario/load_nes.tcl            Local cartridge loader
│   ├── am/                           AM platform, apps and host tests
│   ├── tests/                        Terminal and editor tests
│   └── uart_load.py                  Serial boot image updates
├── hardware/advanced/                DDR, AXI and simulation scripts
├── tools/boot/
│   ├── pack.py                       Local video conversion
│   ├── load.tcl                      JTAG media loader
│   └── tb_boot.sv                    Playback simulation
├── release/maze-easy/                Final bitstream, probes and reports
├── docs/                             System design, simulation guides and images
└── bitstreams/                       Earlier bitstreams
~~~

**Follow the source by feature**

- CPU fetch to memory access · [Pipeline](system/system.srcs/sources_1/new/cpu_core.v) → [Bus interconnect](system/system.srcs/sources_1/new/soc_interconnect.v) → [Caches and DDR](hardware/advanced/README.md)
- Opening to desktop · [Media conversion](tools/boot/pack.py) → [Hardware playback](system/system.srcs/sources_1/new/boot_player.v) → [Display transitions](software/boot.c) → [Menu rendering](software/launcher.c)
- Tilt maze · [Accelerometer sampling](system/system.srcs/sources_1/new/accel_device.v) → [Motion and collisions](software/maze.c) → [Scene rendering](software/maze_view.h) → [VGA output](system/system.srcs/sources_1/new/ddr_video.v)

[Documentation index](docs/README.md) · [System architecture](docs/architecture.md) · [Display and desktop](docs/display.md) · [Tilt maze](docs/maze.md) · [Earlier bitstreams](bitstreams/README.md)

## Authors and credits

MyOS was developed jointly by [@Reese-yskm](https://github.com/Reese-yskm) and [@zbn251240058](https://github.com/zbn251240058).

Original code that the project contributors have the right to license is distributed under [GPL-2.0](LICENSE). Third-party code, fonts and vendor IP retain their respective licenses. See [Licensing](LICENSING.md) and [Third-party notices](THIRD_PARTY_NOTICES.md).

Provide your own local game ROM, source wallpaper, soundtrack and converted media pack. See the [opening sequence tools](tools/boot/README.md) for conversion and loading instructions.
