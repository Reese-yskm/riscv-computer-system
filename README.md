# 仓库使用方法

仓库地址：https://github.com/Reese-yskm/riscv-computer-system

私有仓库需要先接受协作邀请，并使用受邀的 GitHub 账号完成身份验证。

## Windows 获取仓库

在 PowerShell 中进入准备存放项目的目录，再执行：

```powershell
git clone https://github.com/Reese-yskm/riscv-computer-system.git
cd riscv-computer-system
```

使用 Vivado 2020.2 打开 `system/system.xpr`。本地盘符和目录可以自行选择，不要求与其他组员一致。

首次打开时，如果时钟 IP 的生成文件缺失，在 IP Sources 中右键 `clk_wiz_sys`，选择 **Generate Output Products**。

## WSL 获取仓库

如果还要使用 Windows 版 Vivado，应将仓库放在 Windows 本地磁盘上。下面以 D 盘的 `DigitalDesign` 目录为例：

```bash
mkdir -p /mnt/d/DigitalDesign
cd /mnt/d/DigitalDesign
git clone https://github.com/Reese-yskm/riscv-computer-system.git
cd riscv-computer-system
```

此目录在 Windows 中对应 `D:\DigitalDesign\riscv-computer-system`。Windows 版 Vivado 从这个盘符路径打开工程，WSL 可在 `/mnt/d/...` 中编译软件。

如果 Windows 已克隆仓库，WSL 直接进入对应的 `/mnt/盘符/...` 目录即可，不必重复克隆。

不要用 Windows 版 Vivado 从 `\\wsl$\...` 或 `\\wsl.localhost\...` 路径打开 WSL 内部的工程，Vivado 会提示不支持 UNC 路径。

## Linux 获取仓库

在终端执行：

```bash
git clone https://github.com/Reese-yskm/riscv-computer-system.git
cd riscv-computer-system
```

Linux 中运行硬件工程需要安装对应的 Linux 版 Vivado；使用 Windows 版 Vivado 时，按上面的 Windows 或 WSL 方法放置仓库。

## 设置自己的提交身份

每台电脑首次使用该仓库时，在仓库目录内执行，将示例内容替换成自己的信息：

```bash
git config user.name "你的名字或 GitHub 用户名"
git config user.email "你自己的 GitHub 已验证邮箱"
```

提交身份不等于登录凭据。推送时如出现身份验证提示，使用自己的 GitHub 账号完成验证。

## 获取其他组员的更新

开始修改前，在仓库目录内执行：

```bash
git pull --ff-only
```

更新工程前先关闭 Vivado，拉取完成后重新打开。如果本地有未提交修改，先保存并提交自己的修改。若提示分支已分叉或存在冲突，先处理合并，不要强制覆盖。

## 上传自己的修改

保存文件并关闭 Vivado 后，在仓库目录内依次执行：

```bash
git status
git add README.md system/system.xpr system/system.srcs
git diff --cached --stat
git commit -m "说明本次修改内容"
git push
```

上面的 `git add` 上传说明文档和完整 Vivado 工程源文件。以后新增 `software` 等目录时，还需明确加入相应目录，例如 `git add software`。提交前检查暂存列表，确认包含本次需要共享的文件。

必须一起共享 `.xpr`、RTL、头文件、约束、IP 配置 `.xci`、字模及程序初始化文件、仿真源码。仅上传 `.xpr` 无法在另一台电脑完整打开工程。缓存、仿真运行目录和综合产物按 `.gitignore` 排除，无需强制添加。

若 `git push` 提示远端已有新提交，先执行：

```bash
git pull --rebase
git push
```

若出现冲突，解决后执行 `git add <已解决的文件>` 和 `git rebase --continue`，完成后再推送。不要使用 `git push --force` 覆盖组员的提交。

## 多人协作

尽量避免同时修改同一个 RTL 文件或 `system.xpr`。修改工程文件、添加源码或调整 IP 时，先与组员协调；其他人拉取后重新打开工程。

Windows 与 WSL 操作同一份仓库时，依次使用 Git，避免同时提交、拉取或切换分支。
