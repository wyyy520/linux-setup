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
            '运行后通过菜单选择软件，再安装基础终端和选中的软件。' \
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

declare -A selected=()
if [[ $mode != caelestia ]]; then
    [[ -t 0 && -t 1 ]] || die '软件选择需要交互式终端。'
    labels=('Neovim' 'Git' 'Node.js' 'Bun' 'Python' 'uv' 'Google Chrome' 'Clash Verge Rev' 'VS Code' 'TeXstudio' 'Caelestia KDE' 'KVM / virt-manager' 'Steam')
    keys=(nvim git node bun python uv chrome clash vscode texstudio caelestia kvm steam)
    index=0
    original_stty=$(stty -g)
    trap 'stty "$original_stty"; printf "\033[?25h\n"' EXIT
    stty -echo -icanon min 1 time 0
    printf '\033[?25l'
    while true; do
        printf '\033[H\033[2J选择软件：方向键移动，空格勾选或取消，回车确认，q 退出。\n'
        printf '基础终端包括 Kitty、Zsh、插件、Starship 和 JetBrains Mono。\n\n'
        for i in "${!keys[@]}"; do
            cursor=' '; mark=' '
            [[ $i == "$index" ]] && cursor='>'
            [[ ${selected[${keys[$i]}]:-0} == 1 ]] && mark=x
            printf '%s [%s] %s\n' "$cursor" "$mark" "${labels[$i]}"
        done
        IFS= read -rsn1 key || break
        case "$key" in
            ' ') if [[ ${selected[${keys[$index]}]:-0} == 1 ]]; then selected[${keys[$index]}]=0; else selected[${keys[$index]}]=1; fi ;;
            '') break ;;
            q|Q) stty "$original_stty"; printf '\033[?25h\n'; exit 0 ;;
            $'\e')
                if IFS= read -rsn1 -t 0.1 rest && [[ $rest == '[' ]] && IFS= read -rsn1 -t 0.1 rest; then
                    case "$rest" in
                        A) index=$(( (index + ${#keys[@]} - 1) % ${#keys[@]} )) ;;
                        B) index=$(( (index + 1) % ${#keys[@]} )) ;;
                    esac
                fi ;;
        esac
    done
    stty "$original_stty"
    printf '\033[?25h\n'
    trap - EXIT
    [[ $mode != terminal ]] || selected[caelestia]=0
else
    selected[caelestia]=1
fi

if [[ ${selected[caelestia]:-0} == 1 ]]; then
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
sudo dnf install -y curl ca-certificates git-core python3 util-linux
if (( cn_mode )); then
    configure_download_mirrors
fi

if [[ $mode != caelestia ]]; then
    step 'Terminal setup'
    script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
    if [[ -f $script_dir/fedora-terminal.sh ]]; then
        terminal_script=$script_dir/fedora-terminal.sh
    else
        terminal_script=$work_dir/fedora-terminal.sh
        download "${FEDORA_GITHUB_PROXY:-https://gh-proxy.org}/https://raw.githubusercontent.com/wyyy520/linux-setup/main/fedora-terminal.sh" "$terminal_script"
        bash -n "$terminal_script"
    fi
    bash "$terminal_script"
    export PATH="$HOME/.local/bin:$PATH"
    step '安装常用终端工具和中文输入法'
    sudo dnf install -y btop ripgrep fd-find fastfetch \
        fcitx5 fcitx5-rime fcitx5-configtool fcitx5-gtk fcitx5-qt librime-lua
    step '下载并部署雾凇拼音'
    rime_repo=https://github.com/iDvel/rime-ice.git
    if ! git -c credential.helper= clone --depth 1 "$rime_repo" "$work_dir/rime-ice"; then
        rm -rf -- "$work_dir/rime-ice"
        git -c credential.helper= clone --depth 1 \
            "${FEDORA_GITHUB_PROXY:-https://gh-proxy.org}/$rime_repo" "$work_dir/rime-ice"
    fi
    rime_dir="${XDG_DATA_HOME:-$HOME/.local/share}/fcitx5/rime"
    if [[ -d $rime_dir ]]; then
        cp -a -- "$rime_dir" "$backup_dir/rime"
    fi
    mkdir -p "$rime_dir"
    (cd "$work_dir/rime-ice" && tar --exclude=.git -cf - .) | (cd "$rime_dir" && tar -xf -)
    cat > "$rime_dir/default.custom.yaml" <<'RIME'
patch:
  schema_list:
    - schema: rime_ice
RIME
    if command -v rime_deployer >/dev/null 2>&1; then
        rime_deployer --build "$rime_dir" /usr/share/rime-data
    fi
    mkdir -p "$HOME/.config/fcitx5"
    backup_file .config/fcitx5/profile
    cat > "$work_dir/fcitx5-profile" <<'PROFILE'
[Groups/0]
Name=Default
Default Layout=us
DefaultIM=rime

[Groups/0/Items/0]
Name=keyboard-us
Layout=

[Groups/0/Items/1]
Name=rime
Layout=

[GroupOrder]
0=Default
PROFILE
    put_file "$work_dir/fcitx5-profile" .config/fcitx5/profile
    if [[ ${XDG_CURRENT_DESKTOP:-} == *KDE* && ${XDG_SESSION_TYPE:-} == wayland ]]; then
        backup_file .config/kwinrc
        if [[ -f /usr/share/applications/fcitx5-wayland-launcher.desktop ]]; then
            fcitx_desktop=/usr/share/applications/fcitx5-wayland-launcher.desktop
        else
            fcitx_desktop=/usr/share/applications/org.fcitx.Fcitx5.desktop
        fi
        [[ -f $fcitx_desktop ]] || die '找不到 Fcitx 5 的桌面启动文件。'
        kwriteconfig6 --file kwinrc --group Wayland --key InputMethod "$fcitx_desktop"
    elif [[ -f /usr/share/applications/org.fcitx.Fcitx5.desktop ]]; then
        mkdir -p "$HOME/.config/autostart" "$HOME/.config/environment.d"
        cp -f /usr/share/applications/org.fcitx.Fcitx5.desktop "$HOME/.config/autostart/"
        cat > "$work_dir/fcitx5-env.conf" <<'ENV'
GTK_IM_MODULE=fcitx
QT_IM_MODULE=fcitx
XMODIFIERS=@im=fcitx
ENV
        put_file "$work_dir/fcitx5-env.conf" .config/environment.d/fcitx5.conf
    fi
    packages=()
    [[ ${selected[git]:-0} == 1 ]] && packages+=(git)
    [[ ${selected[node]:-0} == 1 || ${selected[bun]:-0} == 1 ]] && packages+=(nodejs npm)
    [[ ${selected[python]:-0} == 1 ]] && packages+=(python3 python3-pip)
    [[ ${selected[texstudio]:-0} == 1 ]] && packages+=(texstudio)
    [[ ${selected[nvim]:-0} == 1 ]] && packages+=(neovim gcc gcc-c++ make cmake)
    [[ ${selected[uv]:-0} == 1 && $cn_mode == 1 ]] && packages+=(python3-pip)
    [[ ${selected[clash]:-0} == 1 ]] && packages+=(xdg-user-dirs)
    if (( ${#packages[@]} )); then sudo dnf install -y "${packages[@]}"; fi
    if [[ ${selected[kvm]:-0} == 1 ]]; then
        step '安装 KVM 和虚拟机管理器'
        sudo dnf install -y qemu-kvm libvirt virt-install virt-manager
        sudo systemctl enable --now libvirtd
        sudo usermod -aG libvirt "$(id -un)"
    fi
    if [[ ${selected[steam]:-0} == 1 ]]; then
        step '通过 Flathub 安装 Steam'
        sudo dnf install -y flatpak
        flatpak remote-add --user --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
        flatpak install --user -y flathub com.valvesoftware.Steam
    fi
    if [[ ${selected[bun]:-0} == 1 ]]; then
        npm install --global --prefix "$HOME/.local" bun
    fi
    if [[ ${selected[uv]:-0} == 1 ]]; then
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
    fi
    if [[ ${selected[vscode]:-0} == 1 ]]; then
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

    fi

    if [[ ${selected[chrome]:-0} == 1 ]]; then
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

    fi

    if [[ ${selected[clash]:-0} == 1 ]]; then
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

    fi
    if [[ ${selected[nvim]:-0} == 1 ]]; then
        if [[ -d "$dotfiles_dir/.git" ]]; then
            git -C "$dotfiles_dir" pull --ff-only
        else
            [[ ! -e "$dotfiles_dir" ]] || die "Existing dotfiles path is not a Git repository."
            git clone --depth 1 https://github.com/CodeOpsHQ/dotfiles.git "$work_dir/dotfiles"
            mv -- "$work_dir/dotfiles" "$dotfiles_dir"
        fi
        [[ -d "$dotfiles_dir/.config/nvim" ]] || die 'Neovim configuration not found.'
        mkdir -p "$HOME/.config"
        if [[ -e "$HOME/.config/nvim" || -L "$HOME/.config/nvim" ]]; then
            cp -a "$HOME/.config/nvim" "$backup_dir/nvim"
            rm -rf -- "$HOME/.config/nvim"
        fi
        cp -a "$dotfiles_dir/.config/nvim" "$HOME/.config/nvim"
        timeout 900 nvim --headless '+Lazy! sync' +qa
    fi
    printf 'done\n' > "$state_dir/terminal-stage"
fi

if [[ ${selected[caelestia]:-0} == 1 ]]; then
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
fi

step '本次脚本执行完成'
printf '个人配置备份 %s\n' "$backup_dir"
printf '原脚本配置备份位于 ~/.dotfiles-backup/\n'
printf '请注销并重新登录，然后打开 Kitty。\n'
