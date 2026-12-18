# Fedora 个人配置

仓库包含完整版和终端简化版。请在常规 DNF 版 Fedora 上，以有 sudo 权限的桌面用户运行。完整版面向 x86_64，终端简化版支持 x86_64 和 aarch64。选择 Caelestia 需要 KDE Plasma 6、Wayland 和 Qt 6.9 以上环境。

## 快速开始

### 完整版与国内网络

```bash
curl -fL https://gh-proxy.org/https://raw.githubusercontent.com/wyyy520/linux-setup/main/fedora-setup.sh -o setup.sh && bash setup.sh --cn
```

下载命令中的代理负责获取主脚本。脚本启动后自动检测 GitHub 直连，连接失败时自动使用代理下载终端子脚本、插件及 Caelestia 资源。你也可以直接使用 `bash setup.sh`，`--cn` 会额外配置国内软件源。

### 完整版与直连网络

```bash
curl -fL https://raw.githubusercontent.com/wyyy520/linux-setup/main/fedora-setup.sh -o setup.sh && bash setup.sh
```

### 终端简化版

国内网络运行以下命令。

```bash
curl -fL https://gh-proxy.org/https://raw.githubusercontent.com/wyyy520/linux-setup/main/fedora-terminal.sh -o terminal.sh && bash terminal.sh --cn
```

直连网络运行以下命令。

```bash
curl -fL https://raw.githubusercontent.com/wyyy520/linux-setup/main/fedora-terminal.sh -o terminal.sh && bash terminal.sh
```

简化版的 `--cn` 启用 GitHub 下载加速。启动依赖使用机器当前的 DNF 仓库，后续受控下载会按当前网络模式选择 Fedora 官方入口或清华镜像。

## 软件菜单

方向键移动，空格勾选或取消，回车开始安装，`q` 退出。可选软件初始均为空选。输入结束或中断时，菜单退出并恢复终端输入状态。

## 安装时的快捷键

下载时会显示 `[q] skip current download   [s] switch CN/direct and retry`，直接按键即可生效。

| 按键 | 行为 |
| --- | --- |
| `q` | 停止当前下载，跳过当前组件，继续下一个组件 |
| `s` | 在国内加速与官方直连之间切换，停止当前下载，再用新网络从头重试 |
| `Ctrl+C` | 中断本次脚本 |

网络模式会保留到本次安装结束。GitHub 切换 `gh-proxy.org` 与官方地址，Fedora 基础仓库和更新仓库切换清华与官方入口，npm、PyPI 和 Chrome 下载也有对应地址。Microsoft、Flathub、COPR、RPM Fusion、Bitbucket 等来源沿用原地址，这些站点的速度仍取决于当前网络。这里的国外模式使用官方直连。

DNF 分为下载和安装事务两个阶段，`q`、`s` 在下载阶段生效。显示 `Applying downloaded RPM packages` 后会等待事务完成。启动脚本所需的 curl、Python、Git 核心等基础依赖先安装，之后启用快捷键。

启动时先检查基础依赖是否已安装，全部齐全就跳过启动阶段的 DNF 调用。完整版自动检测到 GitHub 需要国内加速时，缺失基础依赖的下载也使用临时清华 Fedora 仓库参数。`--cn` 在两个脚本中都为启动依赖启用这些参数。错误信息会包含停止行号和退出码。

Git 克隆保存官方远程地址，通过当前进程的 Git 配置使用加速站。旧安装中保存的本加速站远程地址，在切换直连后也会转换为官方地址。

完整版在安装前、输入法组件处理后及全部组件处理后，通过 `ldd -r` 检查已安装的 Plasma 登录界面、桌面和 KWin 等程序。发现缺失动态库或未定义符号时，自动升级已安装的 KDE Frameworks、Qt、Plasma、KWin 和 SDDM 相关软件包，再次检查。该修复可能下载较多更新，下载阶段支持 `q`、`s`。修复被跳过或失败后，只要动态库检查仍失败，脚本会停止并提示保留当前会话。诊断保存在本次备份目录的 `kde-linkage.log`。此检查覆盖程序启动时可解析的动态库，桌面运行时加载的插件仍需实际会话验证。

终端软件和插件逐项处理。KVM、输入法等带配套配置的组件以任务为单位跳过。跳过插件或 Starship 后，生成的 Zsh 配置会检查相应文件或命令是否存在。已完成的软件安装会保留。

Caelestia 菜单继续使用原来的按键。进入实际下载阶段后，外层终端转发器接管 `q`、`s`，下载结束后交还给菜单。并行下载时 `q` 跳过当前登记的一项，`s` 会让正在下载的任务采用新网络重试。上游缺少被跳过的必要依赖时，后续步骤仍可能报错，可以在其错误菜单中选择 `Ignore` 继续。

最后输出完成、跳过和失败的组件，并将记录保存到本次备份目录的 `install-results.tsv`。通过单文件命令运行时，脚本会自动下载同仓库的 `install-control.sh` 和 `install-control.py`，请将这两个辅助文件与脚本一起推送。

### 完整版默认安装

| 组件 | 配置内容 |
| --- | --- |
| Kitty | Tokyo Night 配色，JetBrains Mono，15 号字号 |
| Zsh | 默认 Shell、命令历史、目录跳转、补全和提示 |
| Zsh 插件 | zsh-completions、zsh-autosuggestions、zsh-syntax-highlighting、fzf-tab、zsh-vi-mode |
| Starship | Tokyo Night 预设 |
| JetBrains Mono | DNF 安装 `jetbrains-mono-fonts` |
| 常用工具 | btop、ripgrep、fd、fastfetch、fzf |
| 中文输入法 | Fcitx 5、Rime、雾凇拼音，默认方案为 `rime_ice` |

简化版安装表中的 Kitty、Zsh、插件、Starship、字体和 fzf。字体使用 Fedora 的 JetBrains Mono，部分依赖 Nerd Font 的提示符图标可能需要额外字体支持。

### 完整版可选软件

| 选项 | 安装行为 |
| --- | --- |
| Neovim | 编辑器和编译依赖，CodeOpsHQ/dotfiles 的 Neovim 配置及插件同步 |
| Git | Fedora Git 软件包 |
| Node.js | Node.js 和 npm |
| Bun | npm 下载官方平台二进制包后安装 Bun、bunx，同时安装 Node.js 和 npm 依赖 |
| Python | Python 和 pip |
| uv | 直连模式下载官方发行包，国内模式下载 wheel 后离线安装到独立 Python 虚拟环境 |
| Chrome | 稳定版 RPM |
| Clash Verge Rev | 最新稳定版 x86_64 RPM，校验架构及发行提供的 SHA-256 |
| VS Code | Microsoft RPM 仓库及编辑器 |
| TeXstudio | 编辑器，TeX Live 可按文档需要另行安装 |
| KVM | QEMU/KVM、libvirt、virt-install、virt-manager，启用服务并加入 libvirt 用户组 |
| Steam | Flathub 当前用户安装 |
| Caelestia KDE | 上游交互式安装器，由其菜单继续选择桌面组件 |

安装流程需要 curl、CA 证书、Git 核心、Python、tar 和 util-linux 等基础依赖。依赖也可能由其他选项带入。KVM 硬件加速取决于宿主机或虚拟机是否开放虚拟化能力。

## 下载源与网络模式

两个脚本默认自动检测 GitHub 网络，依次访问 Raw 子脚本地址和 GitHub 页面，每个地址最多等待 12 秒。任一地址失败时，后续 GitHub 公开资源自动使用第三方 `gh-proxy.org`，并将本次交互下载的初始模式设为国内模式。可用 `FEDORA_GITHUB_PROXY` 指定 HTTPS 加速站。`--cn` 直接启用国内下载模式，同时为完整版保存国内软件源配置。交互下载中的网络切换通过单次命令参数和环境变量生效。

```bash
FEDORA_GITHUB_PROXY=https://gh-proxy.org bash setup.sh --cn
```

完整版 `--cn` 还会检查清华 Fedora 基础仓库与更新仓库，备份并调整 DNF 配置，为安装过程中的 npm、Python、uv、Rust 下载配置镜像。Chrome 优先尝试国内域名。Steam、Microsoft 和其他第三方站点需要当前网络能够访问。

curl 缺失时，先通过现有仓库安装 curl 和 CA 证书，然后检查镜像。首次安装步骤需要现有 DNF 仓库可用。

DNF 仓库调整和 Cargo 镜像文件保存在系统或用户配置中。安装进程设置的 Git URL 重写、npm/Python 环境变量及临时 curl/wget 包装器作用于本次运行及其子进程。后续默认模式运行时，系统已有或此前保存的仓库配置仍会生效。

Caelestia 入口、源码克隆、子模块和安装资源沿用当前运行的网络模式，按 `s` 后的当前任务会使用新模式重试。Bitbucket、RPM Fusion 和 COPR 等站点仍需要能够访问。

Caelestia 内部使用绝对路径调用 curl，本脚本会在其下载函数和 Darkly 版本查询处显式加入 GitHub URL 转换，覆盖安装器二进制、公开 Release API、字体及通过公共下载函数获取的资源。校验摘要流程继续执行。带 Authorization 或用户认证参数的请求使用原始地址，避免将认证信息发给加速站。GitHub 加速服务的实际速度取决于该服务和当前网络，自动检测只判断请求是否成功。

## 中文输入法

完整版从 iDvel/rime-ice 下载雾凇拼音，将配置放到 `${XDG_DATA_HOME:-$HOME/.local/share}/fcitx5/rime`，并写入 Fcitx 5 英文键盘与 Rime 输入组。已有 Rime 数据会先完整备份。

KDE Wayland 使用 KWin 输入法入口启动 Fcitx 5。完成后请注销并重新登录，在输入法设置中检查 Rime，并测试中文输入。其他桌面配置 Fcitx 5 自启动和输入法环境变量。这些桌面会话的实际运行仍待验证。

## Caelestia 与已有配置

已依据本次提供的 `caelestia-main` 源码核对 Fedora 软件清单、配置部署、字体下载和编辑器集成。选择 Caelestia 后，脚本下载带子模块的源码，在独立安装目录内应用兼容调整，再运行其交互式安装器。

| 重合项目 | 合并方式 |
| --- | --- |
| Starship | 复用现有可执行文件，覆盖完整安装及单独 Shell 软件组的检测，沿用 Tokyo Night 预设 |
| Kitty | 终端脚本统一配置 JetBrains Mono、15 号字及 Tokyo Night，跳过上游 Kitty 配置部署 |
| JetBrains Mono | 统一通过 DNF 安装，移除上游 JetBrainsMono.zip 下载、等待及解压步骤 |
| Zsh 与 Fish | 上游菜单默认 Zsh，Fish 默认关闭，安装器返回后恢复进入前的登录 Shell |
| btop、fastfetch、ripgrep、Git、Python | 复用 RPM 已安装检查，保留桌面运行及构建需要的包 |
| VS Code / VSCodium | 编辑器安装由完整版菜单负责，上游对应选项仅对已有编辑器应用设置、快捷键和扩展 |
| 桌面字体 | 默认关闭上游全局字体应用，保留 Material Symbols、Cascadia 等桌面图标和主题字体 |

本次源码中的 Fedora 软件清单和可选应用步骤没有批量安装 Node.js、Bun、uv、Neovim 或 TeXstudio 的步骤。这些软件继续由完整版菜单控制。Caelestia 需要的 Qt/KDE 开发包、CMake、编译工具及 Python 运行依赖会随桌面组件安装。

Caelestia 菜单里的 Fish、默认 Shell、全局字体及整机更新仍可手动调整。脚本将 `SKIP_SYSTEM_UPDATE` 默认设为开启，常规软件安装仍会处理必要的包依赖。VS Code 美化选项默认关闭，开启后会先备份已有的 `settings.json` 和 `keybindings.json`，再应用设置、快捷键和扩展。编辑器文件备份位于 Caelestia 桌面配置备份目录下的 `editors/`。

脚本在运行 Caelestia 前保存现有 Zsh、Kitty、Starship 和 Fcitx 5 输入组配置，安装器返回后恢复这些文件，同时恢复原来的登录 Shell 和已设置的 KWin 输入法入口。安装器返回错误时也会尝试恢复，快照保留在本次备份目录。

Caelestia 仍会下载桌面组件及主题字体、启用 COPR 和 RPM Fusion，并可能替换 FFmpeg 编解码包。美化阶段下载量和编译开销较大，慢速虚拟机可先运行终端简化版。普通 JetBrains Mono 的 Nerd Font 专用图标可能回退到其他字体。

每次美化运行都会保留一个 `~/.local/share/fedora-personal-setup/caelestia-随机串/` 目录，供已安装的桌面组件和维护命令使用。该目录含本脚本的兼容调整，重新应用整套配置请运行本仓库脚本。直接运行上游更新器可能覆盖这些调整。源码 ZIP 的 `src/dots` 等子模块可能为空，实际安装仍需下载子模块。

兼容调整会检查预期源码结构，发现结构变化即停止并提示重新审计。运行时的上游提交号记录在 `caelestia-revision.txt`，便于定位版本。

## 参数

```bash
bash setup.sh --help
bash setup.sh --cn
bash setup.sh --skip-caelestia
bash setup.sh --cn --skip-caelestia
bash setup.sh --caelestia-only
bash setup.sh --cn --caelestia-only
bash terminal.sh --help
bash terminal.sh --cn
```

`--skip-caelestia` 显示软件菜单并安装基础环境。`--caelestia-only` 直接进入 Caelestia 阶段，适合已配置好基础环境后运行。两个阶段参数每次选择一个。

## 备份与恢复

脚本输出本次实际备份路径。默认目录如下，`时间-随机串` 每次运行都会变化。

| 内容 | 默认位置 |
| --- | --- |
| 完整版 | `~/.local/state/fedora-personal-setup/backup-时间-随机串/` |
| 完整版调用的终端备份 | 本次完整版备份目录下的 `terminal/` |
| 简化版独立运行 | `~/.local/state/fedora-terminal/backup-时间-随机串/` |
| 终端配置索引 | 终端备份目录下的 `manifest.tsv` |
| Rime 原数据 | 完整版备份目录下的 `rime/` |
| 原 Neovim 配置 | 完整版备份目录下的 `nvim` |
| Fedora 仓库配置 | 完整版备份目录下的 `system/` |
| 美化前配置快照 | 完整版备份目录下的 `before-caelestia/` |
| Caelestia 桌面配置备份 | 完整版备份目录下的 `caelestia-upstream/年月日_时分秒/` |
| Caelestia 源码版本 | 完整版备份目录下的 `caelestia-revision.txt` |
| 安装结果与跳过记录 | 本次备份目录下的 `install-results.tsv` |

设置 `XDG_STATE_HOME` 时，备份根目录跟随该变量。终端备份的 `files/` 下按原绝对路径保存配置，`manifest.tsv` 每行记录原路径和备份路径。恢复前先检查索引和备份内容，再将需要的文件复制回原位置。

## 完成后与常见问题

- 注销并重新登录，打开 Kitty，检查字号、提示符和中文输入。
- KVM 用户组权限在新登录会话生效，可通过 virt-manager 管理虚拟机。
- Clash Verge Rev 需要填写订阅或配置，RPM 保留在用户下载目录。
- Neovim 可运行 `:checkhealth` 检查插件依赖。
- 下载失败时保留错误输出，检查网络和 `--cn` 后重试。重复运行会复用完整的终端插件目录和已有 Starship，并重新应用配置。
- 网络中断可能留下已完成的软件安装。配置备份用于恢复文件，系统软件包和第三方安装器的整体回滚需要按具体改动处理。

## 验证范围

本次审计通过 66 项语法与隔离逻辑检查，覆盖两个脚本的语法、直连及代理 URL、重复代理前缀、菜单勾选与退出、可选软件依赖、备份与恢复、仓库配置替换，以及本地 Caelestia 源码的兼容调整、调整后的 Bash 语法、编辑器备份和源码结构变化时停止。Fedora 安装、KDE 会话、输入法部署、KVM、Steam 和 Caelestia 的完整实机安装仍待验证。本地 ZIP 对应的远端提交版本尚未确认，运行时会检查实际下载的相关源码结构。

下载控制另有隔离回归测试，覆盖网络 URL 与镜像切换、子模块的 Git 配置、跳过后的进程清理、重试、保留已有目录、JSON 输出以及组件失败后继续执行。运行以下命令验证。

```bash
python3 -m unittest discover -s tests -v
```

Windows 开发环境会跳过 Linux PTY 实际按键测试。Fedora 中的真实终端按键、sudo 下载取消和 Caelestia 转发器仍需要实机验证。

语法回归同时检查三个 Bash 文件、Python 控制器、内嵌 Python 和生成的 Bash 包装器，并检查脚本使用无 BOM 的 LF 换行。启动回归验证已安装依赖跳过 DNF、仅安装缺失依赖以及国内源参数保留 Fedora 版本变量。生成的 Zsh 配置在 Fedora 安装阶段通过 `zsh -n` 检查。
