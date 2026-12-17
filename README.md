# Fedora 个人配置脚本

仓库包含完整版和终端简化版，适用于常规 Fedora 桌面系统。请使用有 sudo 权限的普通用户，在终端运行脚本。

## 完整版

完整版配置终端，并通过菜单选择要安装的软件。运行下面的命令。

```bash
curl -fL https://gh-proxy.org/https://raw.githubusercontent.com/wyyy520/linux-setup/main/fedora-setup.sh -o setup.sh && bash setup.sh
```

在菜单中使用方向键移动，按空格勾选或取消，按回车确认，按 `q` 退出。软件默认未勾选，可选择 Neovim、Git、Node.js、Bun、Python、uv、Chrome、Clash Verge Rev、VS Code、TeXstudio、Caelestia KDE、KVM 和 Steam。

终端基础配置包括 Kitty、Zsh、补全和提示插件、Starship Tokyo Night、JetBrains Mono 字体及 15 号字号。Git 和 Python 等工具也可能作为安装过程的依赖安装，Bun 需要 Node.js。

完整版还会安装 btop、ripgrep、fd、fastfetch，以及 Fcitx 5 和雾凇拼音。输入法配置完成后注销并重新登录，可通过输入法切换键切换英文和雾凇拼音。选择 KVM 会安装虚拟机管理器并启用 libvirt。选择 Steam 会通过 Flathub 安装到当前用户。

如需使用国内镜像，下载脚本后运行。

```bash
bash setup.sh --cn
```

`--cn` 会配置 Fedora 镜像及部分开发工具的下载源。选择 Caelestia 时，请在 KDE Plasma Wayland 会话中运行，并按安装器菜单完成选择。

## 终端简化版

适合只配置终端的情况。脚本会安装 Kitty、Zsh、五个 Zsh 插件、Starship 和 JetBrains Mono 字体，并设置默认 Shell。

```bash
curl -fL https://gh-proxy.org/https://raw.githubusercontent.com/wyyy520/linux-setup/main/fedora-terminal.sh -o terminal.sh && bash terminal.sh
```

## 安装完成后

打开 Kitty 查看终端配置。注销并重新登录后，默认 Shell 的更改会在新会话中生效。脚本会在修改已有配置前进行备份。

以上下载命令使用第三方 GitHub 加速服务，访问速度和可用性取决于网络环境。安装中断后可重新运行脚本，并根据终端显示的错误排查。
