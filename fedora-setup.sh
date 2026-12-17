#!/usr/bin/env bash
# Fedora x86_64 personal setup. Run as the desktop user with bash.
# Sources are downloaded from the projects' official repositories.
# Run with bash fedora-setup.sh [--skip-caelestia | --caelestia-only].
set -Eeuo pipefail

die() { printf '\n错误，%s\n' "$*" >&2; exit 1; }
step() { printf '\n==> %s\n' "$*"; }

mode=all
case "${1:-}" in
    '') ;;
    --skip-caelestia) mode=terminal ;;
    --caelestia-only) mode=caelestia ;;
    -h|--help)
        printf '%s\n' \
            '运行方式 bash fedora-setup.sh [--skip-caelestia | --caelestia-only]' \
            '默认安装全部软件和终端配置，然后打开 Caelestia KDE 官方安装菜单。' \
            '--skip-caelestia  安装软件和终端配置' \
            '--caelestia-only  在完成终端配置后单独运行 KDE 美化阶段'
        exit 0 ;;
    *) die "未知参数 $1。请运行 bash fedora-setup.sh --help" ;;
esac
(( $# <= 1 )) || die '每次最多指定一个选项。'
[[ $(uname -s) == Linux ]] || die '请将此文件复制到 Fedora 后运行。'
(( EUID != 0 )) || die '请使用桌面登录用户执行 bash fedora-setup.sh，安装时会调用 sudo。'
[[ -r /etc/os-release ]] || die '找不到 /etc/os-release。'
# shellcheck disable=SC1091
source /etc/os-release
[[ ${ID:-} == fedora ]] || die '此脚本适用于 Fedora。'
[[ ! -e /run/ostree-booted ]] || die '此脚本使用 dnf，请在常规 Fedora KDE 安装上运行。'
[[ $(uname -m) == x86_64 ]] || die '此脚本对应 x86_64 RPM 软件包。'
command -v sudo >/dev/null || die '需要已配置 sudo 权限的普通用户。'

# 上游配置使用 ~/.config 等固定路径，使用其他 XDG 路径会产生混合配置。
[[ ${XDG_CONFIG_HOME:-$HOME/.config} == "$HOME/.config" ]] || die '请使用默认 XDG_CONFIG_HOME 后运行。'

if [[ $mode != terminal ]]; then
    [[ ${XDG_SESSION_TYPE:-} == wayland ]] || die '请登录 KDE Plasma Wayland 会话，或先使用 --skip-caelestia。'
    [[ ${XDG_CURRENT_DESKTOP:-} == *KDE* ]] || die '请在 KDE Plasma 桌面运行，或先使用 --skip-caelestia。'
    plasma_version=$(plasmashell --version)
    [[ $plasma_version == *' 6.'* ]] || die "Caelestia KDE 需要 Plasma 6，当前为 $plasma_version。"
    qt_version=$(rpm -q --qf '%{VERSION}\n' qt6-qtbase.x86_64 | sort -V | tail -n 1) \
        || die '请先安装 Fedora KDE 的 Qt 6 基础包。'
    [[ $(printf '%s\n' 6.9.0 "$qt_version" | sort -V | head -n 1) == 6.9.0 ]] \
        || die "Caelestia KDE 需要 Qt 6.9+，当前为 $qt_version。请先更新 Fedora。"
    [[ -t 0 && -t 1 ]] || die 'Caelestia 安装菜单需要交互式终端，请直接执行脚本。'
fi

sudo -v
sudo dnf install -y curl ca-certificates git python3 util-linux

state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/fedora-personal-setup"
dotfiles_state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles"
data_dir="$HOME/.local/share/fedora-personal-setup"
dotfiles_dir="$data_dir/dotfiles"
font_dir="${XDG_DATA_HOME:-$HOME/.local/share}/fonts/JetBrainsMonoNerd"
mkdir -p "$state_dir" "$data_dir"
exec 8>"$state_dir/setup.lock"
flock -n 8 || die '另一个 Fedora 配置脚本正在运行。'

backup_dir=$(mktemp -d "$state_dir/backup-$(date +%Y%m%d-%H%M%S)-XXXXXX")
work_dir=$(mktemp -d)
trap 'rm -rf -- "$work_dir"' EXIT
trap 'printf "\n配置在第 %s 行停止。已完成的安装会保留，可修正报错后重试。\n备份目录 %s\n" "$LINENO" "$backup_dir" >&2' ERR

download() {
    curl --fail --location --show-error --retry 3 --connect-timeout 20 \
        --speed-limit 100 --speed-time 120 --proto '=https' --proto-redir '=https' \
        --output "$2" "$1"
}

# 按内容备份软链接指向的文件。写配置时使用原子替换，避免修改上游 Git 工作树。
declare -A saved_files=()
backup_file() {
    local relative=$1
    [[ ${saved_files[$relative]:-} != yes ]] || return 0
    if [[ -e "$HOME/$relative" || -L "$HOME/$relative" ]]; then
        mkdir -p "$backup_dir/$(dirname "$relative")"
        if [[ -f "$HOME/$relative" ]]; then
            cp -pL -- "$HOME/$relative" "$backup_dir/$relative"
        elif [[ -L "$HOME/$relative" ]]; then
            cp -P -- "$HOME/$relative" "$backup_dir/$relative"
        else
            die "预期为配置文件，但发现其他类型：$HOME/$relative"
        fi
    fi
    saved_files[$relative]=yes
}

put_file() {
    local source=$1 relative=$2 temporary
    backup_file "$relative"
    mkdir -p "$HOME/$(dirname "$relative")"
    temporary=$(mktemp "$HOME/$relative.XXXXXX")
    install -m 644 -- "$source" "$temporary"
    mv -fT -- "$temporary" "$HOME/$relative"
}

configure_terminal() {
    step '应用 JetBrains Mono Nerd Font 15、Tokyo Night 和 Zsh 设置'
    starship preset tokyo-night -o "$work_dir/starship.toml"
    put_file "$work_dir/starship.toml" .config/starship.toml

    # 从原仓库重新生成，重复执行时不会叠加自定义片段。
    # STARSHIP_CONFIG 必须在上游初始化 Starship 之前定义。
    cat > "$work_dir/zshrc" <<'ZSH'
# Fedora personal settings, applied before the upstream configuration.
export PATH="$HOME/.local/bin:$PATH"
export STARSHIP_CONFIG="$HOME/.config/starship.toml"
ZSH
    python3 - "$dotfiles_dir/.zshrc" >> "$work_dir/zshrc" <<'PY'
from pathlib import Path
import re
import sys

text = Path(sys.argv[1]).read_text(encoding="utf-8")
settings = {
    "EDITOR": "nvim",
    "VISUAL": "nvim",
    "TERMINAL": "kitty",
    "BROWSER": "google-chrome-stable",
}
for name, value in settings.items():
    text, count = re.subn(
        rf"^export {name}=.*$", f"export {name}={value}", text, flags=re.MULTILINE
    )
    if count != 1:
        raise SystemExit(f"上游 {name} 配置结构发生变化，请检查脚本后继续。")
sys.stdout.write(text)
PY
    put_file "$work_dir/zshrc" .zshrc

    # 保留第一个脚本的 Kitty 设置，在文件末尾覆盖字体、字号和 Shell。
    cp -- "$dotfiles_dir/.config/kitty/kitty.conf" "$work_dir/kitty.conf"
    cat >> "$work_dir/kitty.conf" <<'KITTY'

# Fedora personal overrides.
font_family JetBrainsMono Nerd Font
bold_font auto
italic_font auto
bold_italic_font auto
font_size 15.0
shell /usr/bin/zsh --login
KITTY
    put_file "$work_dir/kitty.conf" .config/kitty/kitty.conf
    mkdir -p "$dotfiles_state_dir"
    printf 'starship\n' > "$dotfiles_state_dir/prompt"

    # 首次安装可能由上游备份旧目录，确保使用原仓库的 Starship 初始化文件。
    put_file "$dotfiles_dir/.config/zsh/prompt-starship.zsh" .config/zsh/prompt-starship.zsh

    zsh_path=$(command -v zsh)
    login_user=$(id -un)
    if [[ $(getent passwd "$login_user" | cut -d: -f7) != "$zsh_path" ]]; then
        sudo chsh -s "$zsh_path" "$login_user"
    fi
    [[ $(getent passwd "$login_user" | cut -d: -f7) == "$zsh_path" ]] \
        || die 'Zsh 默认 Shell 设置尚未生效，请检查账户配置。'
    zsh -n "$HOME/.zshrc"
}

if [[ $mode != caelestia ]]; then
    step '安装 Fedora 软件和 Neovim 编译依赖'
    sudo dnf install --refresh -y \
        kitty zsh neovim nodejs npm python3 python3-pip texstudio \
        gcc gcc-c++ make cmake fontconfig unzip util-linux-user xdg-user-dirs

    step '获取第一个脚本的原始配置'
    if [[ -d "$dotfiles_dir/.git" ]]; then
        git -C "$dotfiles_dir" pull --ff-only
    else
        [[ ! -e "$dotfiles_dir" ]] || die "$dotfiles_dir 已存在且不是 Git 仓库。"
        git clone --depth 1 https://github.com/CodeOpsHQ/dotfiles.git "$work_dir/dotfiles"
        mv -- "$work_dir/dotfiles" "$dotfiles_dir"
    fi
    git -C "$dotfiles_dir" rev-parse HEAD > "$state_dir/dotfiles-commit"

    # 上游会备份旧配置到 ~/.dotfiles-backup，并安装终端工具及 Zinit 插件。
    # GUI 部分由下面负责，以便使用 Kitty 和 JetBrains Mono。
    for relative in .zshrc .config/kitty/kitty.conf .config/starship.toml .config/zsh/prompt-starship.zsh; do
        backup_file "$relative"
    done
    DOTFILES_DIR="$dotfiles_dir" DOTFILES_REPO=https://github.com/CodeOpsHQ/dotfiles.git \
        bash "$dotfiles_dir/bootstrap.sh" --yes --no-gui --prompt starship
    export PATH="$HOME/.local/bin:$PATH"

    step '安装 Bun 和 uv'
    npm install --global --prefix "$HOME/.local" bun
    download https://astral.sh/uv/install.sh "$work_dir/uv-install.sh"
    UV_INSTALL_DIR="$HOME/.local/bin" UV_NO_MODIFY_PATH=1 sh "$work_dir/uv-install.sh"
    bun --version
    uv --version

    step '安装 JetBrains Mono Nerd Font'
    download https://github.com/ryanoasis/nerd-fonts/releases/latest/download/JetBrainsMono.zip "$work_dir/JetBrainsMono.zip"
    python3 - "$work_dir/JetBrainsMono.zip" "$font_dir" <<'PY'
from pathlib import Path, PurePosixPath
import sys
from zipfile import ZipFile

target = Path(sys.argv[2])
target.mkdir(parents=True, exist_ok=True)
with ZipFile(sys.argv[1]) as archive:
    fonts = [entry for entry in archive.infolist() if entry.filename.lower().endswith(".ttf")]
    if not fonts:
        raise SystemExit("字体下载包中没有 TTF 文件。")
    for entry in fonts:
        (target / PurePosixPath(entry.filename).name).write_bytes(archive.read(entry))
PY
    fc-cache -f "$font_dir"
    configure_terminal

    step '检查 Zsh 插件安装'
    printf 'exit\n' | TERM="${TERM:-xterm-256color}" timeout 600 script -qec 'zsh -i' /dev/null
    for plugin in zsh-users---zsh-syntax-highlighting zsh-users---zsh-completions \
        zsh-users---zsh-autosuggestions Aloxaf---fzf-tab jeffreytse---zsh-vi-mode; do
        [[ -d "${XDG_DATA_HOME:-$HOME/.local/share}/zinit/plugins/$plugin/.git" ]] \
            || die "Zsh 插件 $plugin 下载未完成，请检查网络后重新运行。"
    done

    step '配置 VS Code 官方 RPM 源'
    download https://packages.microsoft.com/keys/microsoft.asc "$work_dir/microsoft.asc"
    sudo rpm --import "$work_dir/microsoft.asc"
    cat > "$work_dir/vscode.repo" <<'REPO'
[code]
name=Visual Studio Code
baseurl=https://packages.microsoft.com/yumrepos/vscode
enabled=1
autorefresh=1
type=rpm-md
gpgcheck=1
gpgkey=https://packages.microsoft.com/keys/microsoft.asc
REPO
    if [[ -f /etc/yum.repos.d/vscode.repo ]]; then
        cp -p /etc/yum.repos.d/vscode.repo "$backup_dir/vscode.repo"
    fi
    sudo install -m 644 "$work_dir/vscode.repo" /etc/yum.repos.d/vscode.repo
    sudo dnf install --refresh -y code

    step '安装 Google Chrome 稳定版'
    download https://dl.google.com/linux/linux_signing_key.pub "$work_dir/google-signing-key.pub"
    sudo rpm --import "$work_dir/google-signing-key.pub"
    download https://dl.google.com/linux/direct/google-chrome-stable_current_x86_64.rpm "$work_dir/google-chrome-stable.rpm"
    sudo dnf install -y "$work_dir/google-chrome-stable.rpm"

    step '查询 Clash Verge Rev 最新稳定版 x86_64 RPM'
    download https://api.github.com/repos/clash-verge-rev/clash-verge-rev/releases/latest "$work_dir/clash-release.json"
    python3 - "$work_dir/clash-release.json" > "$work_dir/clash-asset.txt" <<'PY'
import json
import re
import sys

with open(sys.argv[1], encoding="utf-8") as stream:
    release = json.load(stream)
if release.get("draft") or release.get("prerelease"):
    raise SystemExit("预期为正式稳定发行版。")
assets = [
    asset for asset in release.get("assets", [])
    if re.search(r"(?:x86_64|amd64|x64)\.rpm$", asset.get("name", ""), re.IGNORECASE)
]
if len(assets) != 1:
    raise SystemExit(f"需要唯一的 x86_64 RPM，实际匹配到 {len(assets)} 个。")
asset = assets[0]
url = asset["browser_download_url"]
if not url.startswith("https://github.com/clash-verge-rev/clash-verge-rev/releases/download/"):
    raise SystemExit("下载地址与官方仓库不符。")
digest = asset.get("digest") or ""
if digest and not re.fullmatch(r"sha256:[0-9a-fA-F]{64}", digest):
    raise SystemExit("无法识别发行资产的摘要格式。")
for value in (release["tag_name"], asset["name"], url, digest):
    if "\n" in value or "\r" in value:
        raise SystemExit("发行资产元数据包含无效换行。")
    print(value)
PY
    mapfile -t clash_asset < "$work_dir/clash-asset.txt"
    printf '选中版本 %s，资产 %s\n' "${clash_asset[0]}" "${clash_asset[1]}"
    download "${clash_asset[2]}" "$work_dir/clash-verge-rev.rpm"
    if [[ -n ${clash_asset[3]} ]]; then
        printf '%s  %s\n' "${clash_asset[3]#sha256:}" "$work_dir/clash-verge-rev.rpm" | sha256sum --check
    else
        printf '本次发行未提供 GitHub SHA-256 摘要。\n'
    fi
    [[ $(rpm -qp --qf '%{ARCH}' "$work_dir/clash-verge-rev.rpm") == x86_64 ]] \
        || die '下载的 RPM 架构与 x86_64 不符。'
    downloads_dir=$(xdg-user-dir DOWNLOAD)
    mkdir -p "$downloads_dir"
    clash_rpm="$downloads_dir/Clash-Verge-Rev-latest-x86_64.rpm"
    install -m 644 "$work_dir/clash-verge-rev.rpm" "$clash_rpm"
    cp -- "$work_dir/clash-release.json" "$state_dir/clash-release.json"
    sudo dnf install -y "$clash_rpm"
    printf '已保留安装包 %s\n' "$clash_rpm"

    step '初始化原仓库的 Neovim 插件'
    timeout 900 nvim --headless '+Lazy! sync' +qa
    printf '软件与终端阶段完成\n' > "$state_dir/terminal-stage"
else
    export PATH="$HOME/.local/bin:$PATH"
    [[ -f "$state_dir/terminal-stage" && -f "$dotfiles_dir/bootstrap.sh" ]] \
        || die '请先运行 bash fedora-setup.sh --skip-caelestia 完成基础配置。'
fi

if [[ $mode != terminal ]]; then
    step '运行 Caelestia KDE 官方交互式安装器'
    printf '菜单中 Shell / Default shell 请选择 zsh，Packages / Fish shell 可关闭。\n'
    printf '选择安装及所需美化组件，完成后退出安装器返回本脚本。\n'
    download https://gh-proxy.org/https://raw.githubusercontent.com/caelestia-kde/caelestia/main/install.sh "$work_dir/caelestia-install.sh"
    # 安装器需要当前桌面用户、会话环境和 TTY。
    sh "$work_dir/caelestia-install.sh"
    # 在美化阶段结束后再应用一次，保证此时终端符合个人配置。
    configure_terminal
fi

step '本次脚本执行完成'
printf '个人配置备份 %s\n' "$backup_dir"
printf '原脚本配置备份位于 ~/.dotfiles-backup/\n'
printf '请注销并重新登录，然后打开 Kitty。首次使用 Neovim 可运行 :checkhealth。\n'
printf 'TeXstudio 已安装，LaTeX 编译所需的 TeX Live 可按文档需要另行安装。\n'
printf 'Clash Verge Rev 安装后，请在界面中配置自己的订阅或配置文件。\n'
