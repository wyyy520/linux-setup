# Fedora 个人配置

仓库包含完整版和终端简化版。请在常规 DNF 版 Fedora 上，以有 sudo 权限的桌面用户运行。完整版面向 x86_64，终端简化版支持 x86_64 和 aarch64。选择 Caelestia 需要 KDE Plasma 6、Wayland 和 Qt 6.9 以上环境。

## 快速开始

### 完整版与国内网络

```bash
curl -fL https://gh-proxy.org/https://raw.githubusercontent.com/wyyy520/linux-setup/main/fedora-setup.sh -o setup.sh && bash setup.sh --cn
```

下载命令中的代理负责获取脚本，`--cn` 控制脚本运行期间的下载源。两处需要分别指定。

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

简化版的 `--cn` 配置 GitHub 下载加速。Fedora 软件包使用机器当前的 DNF 仓库。

## 软件菜单

方向键移动，空格勾选或取消，回车开始安装，`q` 退出。可选软件初始均为空选。输入结束或中断时，菜单退出并恢复终端输入状态。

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
| Bun | npm 安装 Bun，同时安装 Node.js 和 npm 依赖 |
| Python | Python 和 pip |
| uv | 直连模式运行官方安装器，国内模式使用独立 Python 虚拟环境 |
| Chrome | 稳定版 RPM |
| Clash Verge Rev | 最新稳定版 x86_64 RPM，校验架构及发行提供的 SHA-256 |
| VS Code | Microsoft RPM 仓库及编辑器 |
| TeXstudio | 编辑器，TeX Live 可按文档需要另行安装 |
| KVM | QEMU/KVM、libvirt、virt-install、virt-manager，启用服务并加入 libvirt 用户组 |
| Steam | Flathub 当前用户安装 |
| Caelestia KDE | 上游交互式安装器，由其菜单继续选择桌面组件 |

安装流程需要 curl、CA 证书、Git 核心、Python、tar 和 util-linux 等基础依赖。依赖也可能由其他选项带入。KVM 硬件加速取决于宿主机或虚拟机是否开放虚拟化能力。

## 下载源与网络模式

两个脚本默认使用直连地址。使用 `--cn` 后，GitHub 公开资源使用第三方 `gh-proxy.org`。可用 `FEDORA_GITHUB_PROXY` 指定 HTTPS 加速站。

```bash
FEDORA_GITHUB_PROXY=https://gh-proxy.org bash setup.sh --cn
```

完整版 `--cn` 还会检查清华 Fedora 基础仓库与更新仓库，备份并调整 DNF 配置，为安装过程中的 npm、Python、uv、Rust 下载配置镜像。Chrome 优先尝试国内域名。Steam、Microsoft 和其他第三方站点需要当前网络能够访问。

curl 缺失时，先通过现有仓库安装 curl 和 CA 证书，然后检查镜像。首次安装步骤需要现有 DNF 仓库可用。

DNF 仓库调整和 Cargo 镜像文件保存在系统或用户配置中。安装进程设置的 Git URL 重写、npm/Python 环境变量及临时 curl/wget 包装器作用于本次运行及其子进程。后续默认模式运行时，系统已有或此前保存的仓库配置仍会生效。

Caelestia 入口先尝试原始地址。使用 `--cn` 且原始地址下载失败时，改用代理。默认模式失败时提示使用 `--cn` 重试。

## 中文输入法

完整版从 iDvel/rime-ice 下载雾凇拼音，将配置放到 `${XDG_DATA_HOME:-$HOME/.local/share}/fcitx5/rime`，并写入 Fcitx 5 英文键盘与 Rime 输入组。已有 Rime 数据会先完整备份。

KDE Wayland 使用 KWin 输入法入口启动 Fcitx 5。完成后请注销并重新登录，在输入法设置中检查 Rime，并测试中文输入。其他桌面配置 Fcitx 5 自启动和输入法环境变量。这些桌面会话的实际运行仍待验证。

## Caelestia 与已有配置

Caelestia 使用自己的交互式菜单。上游可能同时管理软件、字体、Shell 和编辑器配置，需要结合它的当前清单选择组件。

脚本在运行 Caelestia 前保存现有 Zsh、Kitty、Starship 和 Fcitx 5 输入组配置，安装器返回后恢复这些文件，同时恢复原来的登录 Shell 和已设置的 KWin 输入法入口。安装器返回错误时也会尝试恢复，快照保留在本次备份目录。

目前无法下载 Caelestia 的当前完整源码，其编程组件清单及跨安装器的重复项目仍待核对。相同软件的 DNF 安装可复用已安装的软件包，上游通过脚本、其他包管理器或源码安装的项目需要逐项检查。收到上游源码后才能确定自动合并规则。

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

设置 `XDG_STATE_HOME` 时，备份根目录跟随该变量。终端备份的 `files/` 下按原绝对路径保存配置，`manifest.tsv` 每行记录原路径和备份路径。恢复前先检查索引和备份内容，再将需要的文件复制回原位置。

## 完成后与常见问题

- 注销并重新登录，打开 Kitty，检查字号、提示符和中文输入。
- KVM 用户组权限在新登录会话生效，可通过 virt-manager 管理虚拟机。
- Clash Verge Rev 需要填写订阅或配置，RPM 保留在用户下载目录。
- Neovim 可运行 `:checkhealth` 检查插件依赖。
- 下载失败时保留错误输出，检查网络和 `--cn` 后重试。重复运行会复用完整的终端插件目录和已有 Starship，并重新应用配置。
- 网络中断可能留下已完成的软件安装。配置备份用于恢复文件，系统软件包和第三方安装器的整体回滚需要按具体改动处理。

## 验证范围

本次审计通过 33 项语法与隔离逻辑检查，覆盖直连及代理 URL、重复代理前缀、菜单勾选与退出、可选软件依赖、备份与恢复、仓库配置替换。Fedora 安装、KDE 会话、输入法部署、KVM、Steam 和 Caelestia 的完整实机安装仍待验证。上游组件去重仍需要当前源码清单。
