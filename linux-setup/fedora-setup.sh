#!/usr/bin/env bash
# Fedora x86_64 personal setup. Run as the desktop user with bash.
# Run with bash fedora-setup.sh --cn to use Chinese package mirrors.
set -Eeuo pipefail

die() { printf '\n错误，%s\n' "$*" >&2; exit 1; }
step() { printf '\n==> %s\n' "$*"; }

mode=all
cn_mode=0
for argument in "$@"; do
case "$argument" in
    --cn) cn_mode=1 ;;
    --skip-caelestia)
        [[ $mode == all ]] || die '请只选择一个安装阶段。'
        mode=terminal ;;
    --caelestia-only)
        [[ $mode == all ]] || die '请只选择一个安装阶段。'
        mode=caelestia ;;
    -h|--help)
        printf '%s\n' \
            '运行方式 bash fedora-setup.sh [--cn] [--skip-caelestia | --caelestia-only]' \
            '默认安装全部软件和终端配置，然后打开 Caelestia KDE 官方安装菜单。' \
            '--cn              使用清华 Fedora/PyPI、npmmirror 和 GitHub 下载加速' \
            'GitHub 加速默认使用第三方 gh-proxy.org，可用 FEDORA_GITHUB_PROXY 指定 HTTPS 地址。' \
            '--skip-caelestia  安装软件和终端配置' \
            '--caelestia-only  在完成终端配置后单独运行 KDE 美化阶段'
        exit 0 ;;
    *) die "未知参数 $argument。请运行 bash fedora-setup.sh --help" ;;
esac
done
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

state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/fedora-personal-setup"
dotfiles_state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles"
data_dir="$HOME/.local/share/fedora-personal-setup"
dotfiles_dir="$data_dir/dotfiles"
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

configure_fedora_mirror() {
    step '配置清华 Fedora 镜像并备份仓库设置'
    local release=${VERSION_ID:-} repo section source_file
    [[ $release =~ ^[0-9]+$ ]] || die '清华源配置需要 Fedora 正式发行版的版本号。'
    command -v curl >/dev/null || die '需要 curl，请先安装 Fedora 的 curl 软件包。'
    # 确认镜像提供当前版本，避免给已归档的版本写入失效地址。
    curl --fail --silent --show-error --location --head --connect-timeout 15 --max-time 30 \
        "https://mirrors.tuna.tsinghua.edu.cn/fedora/releases/$release/Everything/x86_64/os/repodata/repomd.xml" >/dev/null
    mkdir -p "$backup_dir/system"
    cat > "$work_dir/fedora-cn.repo" <<'REPO'
[fedora]
baseurl=https://mirrors.tuna.tsinghua.edu.cn/fedora/releases/$releasever/Everything/$basearch/os/
metalink=
mirrorlist=

[updates]
baseurl=https://mirrors.tuna.tsinghua.edu.cn/fedora/updates/$releasever/Everything/$basearch/
metalink=
mirrorlist=
REPO
    if (( release >= 44 )); then
        repo=/etc/dnf/repos.override.d/90-fedora-personal-cn.repo
        [[ ! -e $repo ]] || sudo cp -p -- "$repo" "$backup_dir/system/fedora-cn-override.repo"
        sudo mkdir -p /etc/dnf/repos.override.d
        sudo install -m 644 "$work_dir/fedora-cn.repo" "$repo"
    else
        # 较早的 DNF 版本直接修改原文件，保留签名检查及其他仓库节。
        for section in fedora updates; do
            if [[ $section == fedora ]]; then
                repo=/etc/yum.repos.d/fedora.repo
            else
                repo=/etc/yum.repos.d/fedora-updates.repo
            fi
            [[ -f $repo ]] || die "找不到 Fedora 仓库文件 $repo。"
            source_file="$work_dir/$(basename "$repo")"
            sudo cp -p -- "$repo" "$backup_dir/system/$(basename "$repo")"
            awk -v target="$section" '
                FNR == NR {
                    if ($0 == "[" target "]") { selected = 1; next }
                    if ($0 ~ /^\[/) selected = 0
                    if (selected && /^baseurl=/) replacement = $0
                    next
                }
                /^\[/ {
                    active = ($0 == "[" target "]")
                    print
                    if (active) { print replacement; found = 1 }
                    next
                }
                active && /^[[:space:]]*#?[[:space:]]*(baseurl|metalink|mirrorlist)[[:space:]]*=/ { next }
                { print }
                END { if (!found || !replacement) exit 1 }
            ' "$work_dir/fedora-cn.repo" "$repo" > "$source_file"
            sudo install -m 644 "$source_file" "$repo"
        done
    fi
}

configure_download_mirrors() {
    step '配置安装过程中的 GitHub、npm、Python 和 Rust 下载源'
    local proxy=${FEDORA_GITHUB_PROXY:-https://gh-proxy.org} count tool
    proxy=${proxy%/}
    [[ $proxy == https://* && $proxy != *[$'\r\n\t @?#']* ]] \
        || die 'FEDORA_GITHUB_PROXY 应填写 HTTPS 加速站地址。'
    export FEDORA_GITHUB_PROXY="$proxy"
    export NPM_CONFIG_REGISTRY=https://registry.npmmirror.com
    export PIP_INDEX_URL=https://pypi.tuna.tsinghua.edu.cn/simple
    export UV_DEFAULT_INDEX="$PIP_INDEX_URL"
    export RUSTUP_DIST_SERVER=https://rsproxy.cn
    export RUSTUP_UPDATE_ROOT=https://rsproxy.cn/rustup

    # Git 环境配置只对当前安装进程及其子进程生效。
    count=${GIT_CONFIG_COUNT:-0}
    [[ $count =~ ^[0-9]+$ ]] || die 'GIT_CONFIG_COUNT 格式无效。'
    export "GIT_CONFIG_KEY_$count=url.$proxy/https://github.com/.insteadOf"
    export "GIT_CONFIG_VALUE_$count=https://github.com/"
    export GIT_CONFIG_COUNT=$((count + 1))
    export GIT_TERMINAL_PROMPT=0

    # 上游安装器、Zinit 和 Neovim 的子进程也使用这些下载入口。
    mkdir -p "$work_dir/network-bin"
    cat > "$work_dir/network-bin/download-wrapper" <<'WRAPPER'
#!/usr/bin/env bash
set -euo pipefail
tool=${0##*/}
arguments=()
for argument in "$@"; do
    case "$argument" in
        https://github.com/*|https://raw.githubusercontent.com/*|https://api.github.com/*)
            argument="$FEDORA_GITHUB_PROXY/$argument" ;;
        https://sh.rustup.rs|https://sh.rustup.rs/)
            argument=https://rsproxy.cn/rustup-init.sh ;;
    esac
    arguments+=("$argument")
done
exec "/usr/bin/$tool" "${arguments[@]}"
WRAPPER
    chmod 755 "$work_dir/network-bin/download-wrapper"
    for tool in curl wget; do
        ln -s download-wrapper "$work_dir/network-bin/$tool"
    done
    export PATH="$work_dir/network-bin:$PATH"
    printf 'GitHub 公开资源使用第三方加速服务 %s\n' "$proxy"

    # Cargo 的依赖源配置保留已有用户配置。
    python3 - "$HOME/.cargo/config" "$HOME/.cargo/config.toml" "$work_dir/cargo-cn.toml" <<'PY'
from pathlib import Path
import sys
import tomllib

legacy, current, output = map(Path, sys.argv[1:])
source = legacy if legacy.exists() else current
text = source.read_text(encoding="utf-8") if source.exists() else ""
config = tomllib.loads(text)
if config.get("source") or config.get("registries"):
    print("沿用已有 Cargo 源配置。")
else:
    addition = '\n[source.crates-io]\nreplace-with = "rsproxy-sparse"\n\n[source.rsproxy-sparse]\nregistry = "sparse+https://rsproxy.cn/index/"\n'
    output.write_text(text + addition, encoding="utf-8")
PY
    if [[ -f "$work_dir/cargo-cn.toml" ]]; then
        if [[ -f $HOME/.cargo/config ]]; then
            put_file "$work_dir/cargo-cn.toml" .cargo/config
        else
            put_file "$work_dir/cargo-cn.toml" .cargo/config.toml
        fi
    fi
}

if (( cn_mode )); then
    configure_fedora_mirror
fi
sudo dnf install -y curl ca-certificates git python3 util-linux
if (( cn_mode )); then
    configure_download_mirrors
fi

configure_terminal() {
    step '应用 JetBrains Mono 15、Tokyo Night 和 Zsh 设置'
    starship preset tokyo-night -o "$work_dir/starship.toml"
    put_file "$work_dir/starship.toml" .config/starship.toml

    # 从原仓库重新生成，重复执行时不会叠加自定义片段。
    # STARSHIP_CONFIG 必须在上游初始化 Starship 之前定义。
    cat > "$work_dir/zshrc" <<'ZSH'
# Fedora personal settings, applied before the upstream configuration.
export PATH="$HOME/.local/bin:$PATH"
export STARSHIP_CONFIG="$HOME/.config/starship.toml"
ZSH
    if (( cn_mode )); then
        cat >> "$work_dir/zshrc" <<'ZSH'
export NPM_CONFIG_REGISTRY=https://registry.npmmirror.com
export PIP_INDEX_URL=https://pypi.tuna.tsinghua.edu.cn/simple
export UV_DEFAULT_INDEX=https://pypi.tuna.tsinghua.edu.cn/simple
export RUSTUP_DIST_SERVER=https://rsproxy.cn
export RUSTUP_UPDATE_ROOT=https://rsproxy.cn/rustup
ZSH
    fi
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
font_family JetBrains Mono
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
    if (( cn_mode )) && ! command -v starship >/dev/null; then
        step '通过 GitHub 加速安装 Starship'
        download https://github.com/starship/starship/releases/latest/download/starship-x86_64-unknown-linux-musl.tar.gz "$work_dir/starship.tar.gz"
        tar -xzf "$work_dir/starship.tar.gz" -C "$work_dir" starship
        mkdir -p "$HOME/.local/bin"
        install -m 755 "$work_dir/starship" "$HOME/.local/bin/starship"
    fi
    export PATH="$HOME/.local/bin:$PATH"
    DOTFILES_DIR="$dotfiles_dir" DOTFILES_REPO=https://github.com/CodeOpsHQ/dotfiles.git \
        bash "$dotfiles_dir/bootstrap.sh" --yes --no-gui --prompt starship
    export PATH="$HOME/.local/bin:$PATH"

    step '安装 Bun 和 uv'
    npm install --global --prefix "$HOME/.local" bun
    if (( cn_mode )); then
        python3 -m venv "$data_dir/uv"
        "$data_dir/uv/bin/python" -m pip install --upgrade uv
        for tool in uv uvx; do
            if [[ -e $HOME/.local/bin/$tool && ! -L $HOME/.local/bin/$tool ]]; then
                backup_file ".local/bin/$tool"
            fi
            ln -sfn "$data_dir/uv/bin/$tool" "$HOME/.local/bin/$tool"
        done
    else
        download https://astral.sh/uv/install.sh "$work_dir/uv-install.sh"
        UV_INSTALL_DIR="$HOME/.local/bin" UV_NO_MODIFY_PATH=1 sh "$work_dir/uv-install.sh"
    fi
    bun --version
    uv --version

    step 'Install JetBrains Mono through DNF'
    sudo dnf install -y jetbrains-mono-fonts
    fc-cache -f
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
    chrome_host=dl.google.com
    if (( cn_mode )); then chrome_host=dl.google.cn; fi
    if ! download "https://$chrome_host/linux/linux_signing_key.pub" "$work_dir/google-signing-key.pub"; then
        download https://dl.google.com/linux/linux_signing_key.pub "$work_dir/google-signing-key.pub"
    fi
    sudo rpm --import "$work_dir/google-signing-key.pub"
    if ! download "https://$chrome_host/linux/direct/google-chrome-stable_current_x86_64.rpm" "$work_dir/google-chrome-stable.rpm"; then
        download https://dl.google.com/linux/direct/google-chrome-stable_current_x86_64.rpm "$work_dir/google-chrome-stable.rpm"
    fi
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
    caelestia_url=https://raw.githubusercontent.com/caelestia-kde/caelestia/main/install.sh
    # Download the actual installer directly, bypassing CN wrappers.
    if /usr/bin/curl -fsSL --connect-timeout 10 --max-time 60 \
        --output "$work_dir/caelestia-install.sh" "$caelestia_url"; then
        step 'Direct download succeeded'
    else
        step 'Direct download failed; retrying through GitHub proxy'
        download "${FEDORA_GITHUB_PROXY:-https://gh-proxy.org}/$caelestia_url" "$work_dir/caelestia-install.sh"
    fi
    sh -n "$work_dir/caelestia-install.sh"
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
