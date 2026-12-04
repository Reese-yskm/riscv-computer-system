# RISC-V 计算机系统大实验

南京大学《数字逻辑与计算机组成》计算机系统实验，小组协作仓库。

目标是将自己的 RISC-V CPU、存储器、键盘和 VGA 显示连接为完整系统，由 CPU 执行 C 程序，实现终端和命令功能。在基础版本验证通过并保存后，再开展 CPU 和其他功能扩展。

## 当前进度

- GitHub 私有仓库已建立，可以进行小组协作。
- Vivado 2020.2 空工程已创建，入口为 `system/system.xpr`。
- 已验证 WSL Ubuntu 中的交叉编译器能够生成 RV32I、ILP32 的目标文件。
- 新工程尚未加入 CPU、外设、约束和仿真代码，暂时不能运行完整仿真、综合或生成可用 bitstream。
- 新工程的启动代码、链接脚本、Makefile 和初始化文件转换脚本尚未加入。

旧实验的测试结果不代表本仓库中新系统已经通过验证。后续进度以提交内容和实际测试记录为准。

## 开发环境

| 项目 | 约定 |
| --- | --- |
| 开发板 | Digilent Nexys A7-100T |
| FPGA 器件 | `xc7a100tcsg324-1` |
| 硬件工具 | Windows，Vivado 2020.2 |
| 板载时钟 | 100 MHz，具体内部时钟和约束随设计确定 |
| 软件编译环境 | 推荐 WSL2 + Ubuntu 24.04 LTS，也可以使用等效 Linux 环境 |
| 交叉工具链 | `riscv64-unknown-elf-gcc`、配套 binutils、Make、Python 3 |
| 基础编译目标 | `-march=rv32i -mabi=ilp32` |
| CPU 扩展目标 | RV32IM；完成验证后才将编译目标改为 `-march=rv32im` |

工具链名称中的 `riscv64` 不代表本项目生成 64 位程序；生成代码的目标由编译选项决定。不启用 CPU 尚未实现的指令扩展，尤其是 16 位压缩指令扩展 `C`。

## 仓库结构

目前实际结构如下：

```text
riscv-computer-system/
├── README.md
├── .gitignore
└── system/
    └── system.xpr
```

后续在 Vivado 工程内创建或复制源码时，会出现 `system/system.srcs/`，用于保存设计源码、测试文件和约束，以及需要的 IP、Block Design 源文件。整个 Vivado 工程保持原有文件夹组织，不要求将源码拆成仓库外部的独立目录。

后续的 C 程序、启动代码、链接脚本和 Makefile 统一放在仓库根目录的 `software/` 下，该目录尚未创建。新增初始化文件的存放位置及生成方式，应在加入文件时同步记录。

## 第一次使用

### 1. 接受邀请并克隆

先使用自己的 GitHub 账号接受仓库协作邀请，再在 Windows PowerShell 中执行：

```powershell
git clone https://github.com/Reese-yskm/riscv-computer-system.git
cd riscv-computer-system
```

可以克隆到自己选择的本地目录，不要求与其他成员使用相同的盘符或用户名。私有仓库访问需要使用已获授权的 GitHub 账号完成身份验证。

设置当前仓库的提交身份，将示例内容替换成自己的信息：

```powershell
git config user.name "你的名字或 GitHub 用户名"
git config user.email "你自己的 GitHub 已验证邮箱"
```

每位成员使用自己的身份，不要复制其他成员的姓名和邮箱。

### 2. 打开硬件工程

使用 Vivado 2020.2 打开：

```text
system/system.xpr
```

检查器件为 `xc7a100tcsg324-1`。当前空工程的顶层显示 `Not defined` 属于正常现象；加入并指定顶层后再进行后续操作。

源码加入工程时，通常选择 **Add Sources**，并勾选 **Copy sources into project**，使文件实际保存在本仓库内。不要让工程依赖某位成员电脑上的旧实验目录。

暂不升级工程或 IP 到其他 Vivado 版本。需要升级时先与组员确认，并在独立分支验证。

### 3. 准备软件工具链

在 Ubuntu 终端执行：

```bash
sudo apt update
sudo apt install make gcc-riscv64-unknown-elf binutils-riscv64-unknown-elf python3
```

检查安装：

```bash
riscv64-unknown-elf-gcc --version
riscv64-unknown-elf-objdump --version
make --version
```

Windows 中负责管理仓库、运行 Vivado，WSL 中负责交叉编译。两边使用同一份工作目录，不需要分别复制软件源码。

例如仓库在 Windows 的 `F:\DigitalDesign\riscv-computer-system` 时，在 WSL 中对应：

```bash
cd /mnt/f/DigitalDesign/riscv-computer-system
```

请根据自己的实际克隆路径修改命令。`software/` 和编译规则加入后，再按本文件更新后的步骤编译；目前没有可直接执行的完整软件构建命令。

## 小组日常协作

### 开始工作

先保存本地修改并运行 `git status`。工作区干净后，在 Windows PowerShell 中更新主分支，并为自己的任务建立分支：

```powershell
git switch main
git pull --ff-only
git switch -c feature/keyboard-mmio
```

`feature/keyboard-mmio` 只是示例，请按任务命名。已有任务分支使用 `git switch 分支名` 返回，不要重复创建。

`git pull --ff-only` 失败或切换分支提示本地修改时，先检查状态和原因，不要通过强制覆盖来解决。

### 保存并上传修改

在仓库根目录执行：

```powershell
git status --short
git diff
git add .
git diff --cached --stat
git diff --cached
```

确认暂存内容属于本次任务，且没有缓存、大文件或无关改动后：

```powershell
git commit -m "feat: add keyboard MMIO buffer"
git push -u origin feature/keyboard-mmio
```

同一分支后续推送使用 `git push`。提交说明应准确描述本次内容，同时在 Pull Request 中记录做过哪些测试、哪些尚未验证。

### 合并与同步

1. 在 GitHub 为任务分支创建 Pull Request，目标分支选择 `main`。
2. 由另一位组员检查接口、代码、初始化依赖和测试结果，再合并。
3. 主分支更新后，其他成员在工作区干净时执行：

```powershell
git switch main
git pull --ff-only
```

尽量分工编辑不同模块。`.xpr`、`.bd` 等公共工程配置由负责集成的成员协调修改，减少多人同时改动造成的冲突。更新或切换涉及工程配置的版本前，先关闭 Vivado 工程，更新后重新打开，避免旧会话覆盖新的工程文件。

合并冲突需要阅读并协调解决；不要随意强制推送、删除组员改动或重写共享历史。

## 哪些文件需要上传

必须保存能够重新构建系统的输入文件，包括：

- `.xpr` 工程文件。
- 所有设计和仿真源码，如 `.v`、`.sv`、`.vh`。
- `.xdc` 引脚和时序约束。
- 必需的 `.mem`、`.hex`、`.coe` 等初始化文件，或能可靠生成它们的源码和脚本。
- IP、Block Design 的源配置，如 `.xci`、`.bd`，以及重建所需的 Tcl、自定义 IP 源码和配置文件。
- C 软件、启动代码、链接脚本、Makefile 和文件转换脚本。
- 必要的说明文档与测试记录。

只提交 `.xpr` 不能交付一个已经加入源码的工程。每次提交都要确认实际被引用的文件一并存在于仓库中。

`.gitignore` 当前排除了 Vivado 缓存、综合与实现结果、仿真生成目录、波形和软件编译产物等。这些文件仍然保留在本机，只是不进入 Git 历史。组员需要重新运行相应生成、仿真和综合步骤。

默认不跟踪 `.bit`、`.bin`、`.dcp` 等产物。后续若某个外部 IP 或资源确实需要被忽略的文件类型，应逐项核对后调整规则，不要直接强制添加整个生成目录。需要分发已验证 bitstream 时，可通过 GitHub Release 单独提供，并注明对应源码提交。

## 保证组员可以使用

每次接入模块或 IP，检查以下事项：

1. **路径可移植**：工程引用和脚本不写死某位成员的盘符、用户名或旧工程路径。
2. **初始化文件齐全**：`$readmemh` 等使用的文件必须随仓库提供，并验证 Vivado 仿真与综合都能找到；相对路径是相对实际运行目录解析的，不能只看源码所在目录。
3. **IP 可以重建**：保存配置和必要依赖，记录 IP 仓库、板卡文件等外部环境要求；不能仅依赖本机缓存或生成网表。
4. **软硬件接口一致**：地址表、寄存器定义、显存布局、数据宽度和读写时序发生变化时，同步修改驱动和文档。C 中外设内存映射访问使用 `volatile`。
5. **编译目标匹配 CPU**：用反汇编核对指令集，未验证 RV32IM 前继续使用 RV32I 目标。
6. **实际从干净目录验证**：重要阶段推送后，克隆到另一个目录，打开工程并重新生成所需 IP、运行仿真、综合和实现。最后由另一位组员在自己的电脑上复核。

出现缺文件、IP 锁定、初始化失败或版本不兼容时，应修正仓库和说明后重新验证，不能仅因为原开发目录可以运行就判定交付成功。

## 开发与验证顺序

以课程 `lab12.pdf` 和本年度《计算机系统实验介绍》为依据。创意方案由小组讨论确定。

1. 确定总体结构、访存接口、地址分配和时钟复位方案，为后续 AXI、DDR 扩展保留接口边界。
2. 打通 C 编译、链接、初始化文件生成和 CPU 执行流程，显示 `Hello World!`。
3. 加入键盘缓冲区和软件终端，实现输入回显、换行、删除和滚屏。
4. 实现 `hello`、`time`、`fib n` 及未知命令提示。
5. 分模块和整体仿真，检查时序约束、实现结果，最后实际上板验证。
6. 基础系统验证通过后，保存明确的提交和版本标签，再推进 RV32IM 等后续扩展。

版本标签只能标记实际达到的阶段。仿真通过、时序通过、上板通过分别记录，尚未完成的验证不能写成通过。
