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
            '自动检测 GitHub 直连，失败时使用第三方 gh-proxy.org；--cn 同时配置国内软件源。' \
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
    labels=('Neovim' 'Git' 'Node.js' 'Bun' 'Python' 'uv' 'Google Chrome' 'Clash Verge Rev' 'VS Code' 'TeXstudio' 'KVM / virt-manager' 'Steam')
    keys=(nvim git node bun python uv chrome clash vscode texstudio kvm steam)
    if [[ $mode == all ]]; then
        labels+=('Caelestia KDE')
        keys+=(caelestia)
    fi
    index=0
    original_stty=$(stty -g)
    trap 'stty "$original_stty"; printf "\033[?25h\n"' EXIT
    stty -echo -icanon min 1 time 0
    trap 'exit 130' INT
    trap 'exit 143' TERM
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
        IFS= read -rsn1 key || exit 1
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
    trap - INT TERM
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
data_dir="$HOME/.local/share/fedora-personal-setup"
dotfiles_dir="$data_dir/dotfiles"
mkdir -p "$state_dir" "$data_dir"
command -v flock >/dev/null || sudo dnf install -y util-linux
exec 8>"$state_dir/setup.lock"
flock -n 8 || die '另一个 Fedora 配置脚本正在运行。'

backup_dir=$(mktemp -d "$state_dir/backup-$(date +%Y%m%d-%H%M%S)-XXXXXX")
work_dir=$(mktemp -d)
caelestia_restore_pending=0
restore_caelestia_configs() {
    (( caelestia_restore_pending )) || return 0
    local destination staged
    while IFS= read -r destination; do
        mkdir -p "$(dirname "$destination")" || return 1
        staged=$(mktemp "$destination.restore.XXXXXX") || return 1
        cp -p -- "$backup_dir/before-caelestia/files$destination" "$staged" || return 1
        mv -fT -- "$staged" "$destination" || return 1
    done < "$backup_dir/before-caelestia/files.txt"
    if [[ -n ${caelestia_input_method:-} ]]; then
        kwriteconfig6 --file kwinrc --group Wayland --key InputMethod "$caelestia_input_method" || return 1
    fi
    if [[ -n ${caelestia_login_shell:-} && $(getent passwd "$(id -un)" | cut -d: -f7) != "$caelestia_login_shell" ]]; then
        sudo chsh -s "$caelestia_login_shell" "$(id -un)" || return 1
    fi
    caelestia_restore_pending=0
}
cleanup() {
    local status=$?
    trap - EXIT
    if ! restore_caelestia_configs; then
        printf '恢复终端配置失败，请从 %s/before-caelestia 手动恢复。\n' "$backup_dir" >&2
        status=1
    fi
    if declare -F control_cleanup >/dev/null; then control_cleanup; fi
    rm -rf -- "$work_dir"
    exit "$status"
}
trap cleanup EXIT
trap 'status=$?; printf "\n配置在第 %s 行停止，退出码 %s。已完成的安装会保留，可修正报错后重试。\n备份目录 %s\n" "$LINENO" "$status" "$backup_dir" >&2; exit "$status"' ERR

github_url() {
    if (( ${github_proxy_mode:-$cn_mode} )); then
        case $1 in
            https://github.com/*|https://raw.githubusercontent.com/*|https://api.github.com/*)
                printf '%s/%s\n' "${FEDORA_GITHUB_PROXY%/}" "$1"; return ;;
        esac
    fi
    printf '%s\n' "$1"
}

download() {
    if declare -F controlled_download >/dev/null; then
        controlled_download curl --fail --location --show-error --retry 3 \
            --connect-timeout 20 --speed-limit 100 --speed-time 120 \
            --proto '=https' --proto-redir '=https' --output "$2" "$1"
        return $?
    fi
    /usr/bin/curl --fail --location --show-error --retry 3 --connect-timeout 20 \
        --speed-limit 100 --speed-time 120 --proto '=https' --proto-redir '=https' \
        --output "$2" "$(github_url "$1")"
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
    local release=${VERSION_ID:-} repo section source_file restore_repo
    [[ $release =~ ^[0-9]+$ ]] || die '清华源配置需要 Fedora 正式发行版的版本号。'
    command -v curl >/dev/null || die '需要 curl，请先安装 Fedora 的 curl 软件包。'
    # 确认镜像提供当前版本，避免给已归档的版本写入失效地址。
    curl --fail --silent --show-error --location --head --connect-timeout 15 --max-time 30 \
        "https://mirrors.tuna.tsinghua.edu.cn/fedora/releases/$release/Everything/x86_64/os/repodata/repomd.xml" >/dev/null
    curl --fail --silent --show-error --location --head --connect-timeout 15 --max-time 30 \
        "https://mirrors.tuna.tsinghua.edu.cn/fedora/updates/$release/Everything/x86_64/repodata/repomd.xml" >/dev/null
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
    # 修改实际仓库文件，保留签名检查及其他仓库节。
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
    done
    for repo in /etc/yum.repos.d/fedora.repo /etc/yum.repos.d/fedora-updates.repo; do
        if ! sudo install -m 644 "$work_dir/$(basename "$repo")" "$repo"; then
            for restore_repo in /etc/yum.repos.d/fedora.repo /etc/yum.repos.d/fedora-updates.repo; do
                sudo cp -p -- "$backup_dir/system/$(basename "$restore_repo")" "$restore_repo"
            done
            die 'Failed to install repository configuration; restored original files.'
        fi
    done
    # 迁移此脚本旧版本创建的覆盖文件，防止它继续覆盖基础仓库设置。
    repo=/etc/dnf/repos.override.d/90-fedora-personal-cn.repo
    if [[ -f $repo ]]; then
        sudo cp -p -- "$repo" "$backup_dir/system/90-fedora-personal-cn.repo"
        sudo rm -- "$repo"
    fi
}

configure_download_mirrors() {
    step '配置安装过程中的 GitHub 下载加速'
    local proxy=${FEDORA_GITHUB_PROXY:-https://gh-proxy.org} count tool
    proxy=${proxy%/}
    [[ $proxy == https://* && $proxy != *[$'\r\n\t @?#']* ]] \
        || die 'FEDORA_GITHUB_PROXY 应填写 HTTPS 加速站地址。'
    export FEDORA_GITHUB_PROXY="$proxy"
    if (( cn_mode )); then
    export NPM_CONFIG_REGISTRY=https://registry.npmmirror.com
    export PIP_INDEX_URL=https://pypi.tuna.tsinghua.edu.cn/simple
    export UV_DEFAULT_INDEX="$PIP_INDEX_URL"
    export RUSTUP_DIST_SERVER=https://rsproxy.cn
    export RUSTUP_UPDATE_ROOT=https://rsproxy.cn/rustup
    fi
    export FEDORA_SETUP_CN_MODE="$cn_mode"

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
            if [[ ${FEDORA_SETUP_CN_MODE:-0} == 1 ]]; then
                argument=https://rsproxy.cn/rustup-init.sh
            fi ;;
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

    (( cn_mode )) || return 0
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

# Check installed RPMs before asking DNF to load repository metadata.
bootstrap_packages() {
    local package repo path
    local -a missing=() options=()
    for package in "$@"; do
        if ! rpm -q "$package" >/dev/null 2>&1; then missing+=("$package"); fi
    done
    if (( ${#missing[@]} == 0 )); then return 0; fi
    if (( ${github_proxy_mode:-$cn_mode} )); then
        for repo in fedora updates; do
            if [[ $repo == fedora ]]; then
                path='releases/$releasever/Everything/$basearch/os/'
            else
                path='updates/$releasever/Everything/$basearch/'
            fi
            options+=("--setopt=$repo.baseurl=https://mirrors.tuna.tsinghua.edu.cn/fedora/$path"
                "--setopt=$repo.metalink=" "--setopt=$repo.mirrorlist=")
        done
    fi
    sudo dnf "${options[@]}" install -y --setopt=install_weak_deps=False "${missing[@]}"
}

# curl is required before probing GitHub or checking mirror availability.
if ! command -v curl >/dev/null || ! rpm -q ca-certificates >/dev/null 2>&1; then
    bootstrap_packages curl ca-certificates
fi
github_proxy_mode=$cn_mode
if (( ! github_proxy_mode )); then
    step '检测 GitHub 直连'
    for probe_url in \
        https://raw.githubusercontent.com/wyyy520/linux-setup/main/fedora-terminal.sh \
        https://github.com/starship/starship; do
        if ! /usr/bin/curl -fsSL --connect-timeout 5 --max-time 12 \
            --output /dev/null "$probe_url"; then
            github_proxy_mode=1
            printf 'GitHub 直连失败，自动启用下载代理。\n'
            break
        fi
    done
fi
if (( cn_mode )); then
    configure_fedora_mirror
fi
bootstrap_packages curl ca-certificates git-core python3 util-linux
if (( github_proxy_mode )); then
    configure_download_mirrors
fi

# Download the shared controls once. Child installers reuse these exact files.
setup_script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
control_dir=$setup_script_dir
if [[ ! -f $control_dir/install-control.sh || ! -f $control_dir/install-control.py ]]; then
    control_dir="$work_dir/controls"
    mkdir -p "$control_dir"
    for control_file in install-control.sh install-control.py; do
        download "https://raw.githubusercontent.com/wyyy520/linux-setup/main/$control_file" "$control_dir/$control_file"
    done
fi
export FEDORA_INSTALL_CONTROL="$control_dir/install-control.sh"
bash -n "$FEDORA_INSTALL_CONTROL"
python3 -c 'import ast,sys; ast.parse(open(sys.argv[1]).read())' "$control_dir/install-control.py"
source "$FEDORA_INSTALL_CONTROL"
initial_network=direct
(( ! github_proxy_mode )) || initial_network=cn
control_initialize "$initial_network"
mkdir -p "$HOME/.local/bin"
export PATH="$HOME/.local/bin:$PATH"

check_kde_linkage() {
    local program output status failed=0
    local report="$backup_dir/kde-linkage.log"
    printf '\n=== KDE linkage check %s ===\n' "$(date -Iseconds)" >> "$report"
    for program in /usr/libexec/plasma-login-greeter /usr/bin/plasma-login-wallpaper \
        /usr/bin/plasmashell /usr/bin/kwin_wayland /usr/bin/kded6 /usr/bin/sddm-greeter-qt6; do
        [[ -x $program ]] || continue
        status=0
        output=$(LC_ALL=C ldd -r "$program" 2>&1) || status=$?
        printf '\n%s\n%s\n' "$program" "$output" >> "$report"
        if (( status != 0 )) || grep -Eq 'undefined symbol:|=> not found' <<< "$output"; then
            printf 'KDE 动态库检查失败 %s，详情 %s\n' "$program" "$report" >&2
            failed=1
        fi
    done
    return "$failed"
}

repair_kde_libraries() {
    local package
    local -a packages=()
    # Upgrade the installed framework families together after a linkage failure.
    # RPM dependencies alone may accept an older library lacking a new symbol.
    while IFS= read -r package; do
        case $package in
            kf6-*|qt6-*|plasma-*|kwin|kwin-*|sddm|sddm-*) packages+=("$package") ;;
        esac
    done < <(rpm -qa --qf '%{NAME}.%{ARCH}\n')
    (( ${#packages[@]} > 0 )) || return 1
    controlled_dnf upgrade -y "${packages[@]}"
    check_kde_linkage
}

ensure_kde_libraries() {
    if check_kde_linkage; then return 0; fi
    step '检测到 KDE 动态库不兼容，升级已安装的 KDE、Qt 组件'
    run_component kde-library-repair repair_kde_libraries
    if ! check_kde_linkage; then
        die "KDE 动态库仍不兼容，请保留当前会话。检查 $backup_dir/kde-linkage.log 并完成依赖修复后再注销或重启。"
    fi
}

# Detect a pre-existing broken login stack before changing desktop components.
ensure_kde_libraries

if [[ $mode != caelestia ]]; then
    install_terminal() {
    step 'Terminal setup'
    script_dir=$setup_script_dir
    if [[ -f $script_dir/fedora-terminal.sh ]]; then
        terminal_script=$script_dir/fedora-terminal.sh
    else
        terminal_script=$work_dir/fedora-terminal.sh
        download https://raw.githubusercontent.com/wyyy520/linux-setup/main/fedora-terminal.sh "$terminal_script"
        bash -n "$terminal_script"
    fi
    terminal_arguments=()
    (( ! github_proxy_mode )) || terminal_arguments+=(--cn)
    FEDORA_TERMINAL_BACKUP_DIR="$backup_dir/terminal" bash "$terminal_script" "${terminal_arguments[@]}"
    export PATH="$HOME/.local/bin:$PATH"
    }
    run_component terminal install_terminal
    install_input_method() {
    step '安装常用终端工具和中文输入法'
    sudo dnf install -y btop ripgrep fd-find fastfetch \
        fcitx5 fcitx5-rime fcitx5-configtool fcitx5-gtk fcitx5-qt librime-lua
    step '下载并部署雾凇拼音'
    rime_repo=https://github.com/iDvel/rime-ice.git
    git -c credential.helper= clone --depth 1 "$rime_repo" "$work_dir/rime-ice"
    rime_dir="${XDG_DATA_HOME:-$HOME/.local/share}/fcitx5/rime"
    if [[ -d $rime_dir ]]; then
        mkdir -p "$backup_dir/rime"
        cp -a -- "$rime_dir/." "$backup_dir/rime/"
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
        printf 'XMODIFIERS=@im=fcitx\n' > "$work_dir/fcitx5-env.conf"
        put_file "$work_dir/fcitx5-env.conf" .config/environment.d/fcitx5.conf
        if [[ -f /usr/share/applications/fcitx5-wayland-launcher.desktop ]]; then
            fcitx_desktop=/usr/share/applications/fcitx5-wayland-launcher.desktop
        else
            fcitx_desktop=/usr/share/applications/org.fcitx.Fcitx5.desktop
        fi
        [[ -f $fcitx_desktop ]] || die '找不到 Fcitx 5 的桌面启动文件。'
        kwriteconfig6 --file kwinrc --group Wayland --key InputMethod "$fcitx_desktop"
    elif [[ -f /usr/share/applications/org.fcitx.Fcitx5.desktop ]]; then
        mkdir -p "$HOME/.config/autostart" "$HOME/.config/environment.d"
        put_file /usr/share/applications/org.fcitx.Fcitx5.desktop .config/autostart/org.fcitx.Fcitx5.desktop
        cat > "$work_dir/fcitx5-env.conf" <<'ENV'
GTK_IM_MODULE=fcitx
QT_IM_MODULE=fcitx
XMODIFIERS=@im=fcitx
ENV
        put_file "$work_dir/fcitx5-env.conf" .config/environment.d/fcitx5.conf
    fi
    }
    run_component input-method install_input_method
    ensure_kde_libraries
    packages=()
    [[ ${selected[git]:-0} == 1 ]] && packages+=(git)
    [[ ${selected[node]:-0} == 1 || ${selected[bun]:-0} == 1 ]] && packages+=(nodejs npm)
    [[ ${selected[python]:-0} == 1 ]] && packages+=(python3 python3-pip)
    [[ ${selected[texstudio]:-0} == 1 ]] && packages+=(texstudio)
    [[ ${selected[nvim]:-0} == 1 ]] && packages+=(neovim gcc gcc-c++ make cmake)
    [[ ${selected[uv]:-0} == 1 && $cn_mode == 1 ]] && packages+=(python3-pip)
    [[ ${selected[clash]:-0} == 1 ]] && packages+=(xdg-user-dirs)
    install_rpm_package() { sudo dnf install -y "$1"; }
    for package in "${packages[@]}"; do
        run_component "$package" install_rpm_package "$package"
    done
    install_kvm() {
        step '安装 KVM 和虚拟机管理器'
        sudo dnf install -y qemu-kvm libvirt virt-install virt-manager
        if systemctl list-unit-files virtqemud.socket --no-legend | grep -q '^virtqemud.socket'; then
            sudo systemctl enable --now virtqemud.socket virtnetworkd.socket
        else
            sudo systemctl enable --now libvirtd
        fi
        sudo usermod -aG libvirt "$(id -un)"
    }
    if [[ ${selected[kvm]:-0} == 1 ]]; then
        run_component kvm install_kvm
    fi
    install_steam() {
        step '通过 Flathub 安装 Steam'
        sudo dnf install -y flatpak
        flatpak remote-add --user --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
        controlled_download flatpak install --user -y --no-deploy flathub com.valvesoftware.Steam
        flatpak install --user -y --no-pull flathub com.valvesoftware.Steam
    }
    if [[ ${selected[steam]:-0} == 1 ]]; then
        run_component steam install_steam
    fi
    install_bun() {
        mkdir -p "$work_dir/bun"
        controlled_download npm pack @oven/bun-linux-x64 --pack-destination "$work_dir/bun"
        local -a archives=("$work_dir"/bun/oven-bun-linux-x64-*.tgz)
        [[ ${#archives[@]} == 1 && -f ${archives[0]} ]] || die 'Bun 安装包数量异常。'
        tar -xzf "${archives[0]}" -C "$work_dir/bun" package/bin/bun
        install -m 755 "$work_dir/bun/package/bin/bun" "$HOME/.local/bin/bun"
        ln -sfn bun "$HOME/.local/bin/bunx"
    }
    if [[ ${selected[bun]:-0} == 1 ]]; then
        run_component bun install_bun
    fi
    install_uv() {
        if (( cn_mode )); then
            python3 -m venv "$data_dir/uv"
            mkdir -p "$work_dir/uv-wheels"
            controlled_download pip download --dest "$work_dir/uv-wheels" uv
            "$data_dir/uv/bin/python" -m pip install --no-index --find-links "$work_dir/uv-wheels" --upgrade uv
            for tool in uv uvx; do
                if [[ -e $HOME/.local/bin/$tool && ! -L $HOME/.local/bin/$tool ]]; then
                    backup_file ".local/bin/$tool"
                fi
                ln -sfn "$data_dir/uv/bin/$tool" "$HOME/.local/bin/$tool"
            done
        else
            download https://github.com/astral-sh/uv/releases/latest/download/uv-x86_64-unknown-linux-gnu.tar.gz "$work_dir/uv.tar.gz"
            tar -xzf "$work_dir/uv.tar.gz" -C "$work_dir"
            install -m 755 "$work_dir/uv-x86_64-unknown-linux-gnu/uv" "$HOME/.local/bin/uv"
            install -m 755 "$work_dir/uv-x86_64-unknown-linux-gnu/uvx" "$HOME/.local/bin/uvx"
        fi
    }
    if [[ ${selected[uv]:-0} == 1 ]]; then
        run_component uv install_uv
    fi
    install_vscode() {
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

    }
    if [[ ${selected[vscode]:-0} == 1 ]]; then
        run_component vscode install_vscode
    fi
    install_chrome() {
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

    }
    if [[ ${selected[chrome]:-0} == 1 ]]; then
        run_component chrome install_chrome
    fi
    install_clash() {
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

    }
    if [[ ${selected[clash]:-0} == 1 ]]; then
        run_component clash install_clash
    fi
    install_nvim() {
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
            mv -- "$HOME/.config/nvim" "$backup_dir/nvim"
        fi
        cp -a "$dotfiles_dir/.config/nvim" "$HOME/.config/nvim"
        controlled_download nvim --headless '+Lazy! sync' +qa
    }
    if [[ ${selected[nvim]:-0} == 1 ]]; then
        run_component nvim install_nvim
    fi
    printf 'done\n' > "$state_dir/terminal-stage"
fi

install_caelestia() {
    step '准备 Caelestia KDE 集成安装器'
    export PATH="$HOME/.local/bin:$PATH"
    if ! rpm -q jetbrains-mono-fonts >/dev/null 2>&1; then
        sudo dnf install -y jetbrains-mono-fonts
    fi
    printf '菜单默认使用 Zsh，关闭 Fish 和整机更新。VS Code 选项仅配置已安装的编辑器。\n'
    printf '选择安装及所需美化组件，完成后退出安装器返回本脚本。\n'
    caelestia_url=https://raw.githubusercontent.com/caelestia-kde/caelestia/main/install.sh
    download "$caelestia_url" "$work_dir/caelestia-install.sh"
    sh -n "$work_dir/caelestia-install.sh"
    # Keep the adapted checkout at a stable location for installed launchers.
    # Each run gets its own checkout, so upstream updates cannot overwrite patches.
    caelestia_dir=$(mktemp -d "$data_dir/caelestia-XXXXXXXX")
    git clone --depth 1 --recurse-submodules --shallow-submodules \
        https://github.com/caelestia-kde/caelestia.git "$caelestia_dir"
    git -C "$caelestia_dir" rev-parse HEAD > "$backup_dir/caelestia-revision.txt"
    python3 - "$caelestia_dir" <<'CAELESTIA_PY'
import json
import re
import sys
from pathlib import Path

root = Path(sys.argv[1])
changes = {}


def replace_once(text, old, new):
    if text.count(old) != 1:
        raise SystemExit("Caelestia source changed. Integration needs review: " + old[:100])
    return text.replace(old, new, 1)


packages_path = root / "installer/distro/fedora/packages.sh"
packages = packages_path.read_text(encoding="utf-8")
# The terminal stage installs Starship outside RPM. Reuse it in every package group.
shell_array = re.search(r"SHELL_PACKAGES=\((.*?)\)", packages, re.S)
if shell_array is None or shell_array.group(1).split().count("starship") != 1:
    raise SystemExit("Caelestia shell package list needs review.")
array_end = shell_array.end()
packages = packages[:array_end] + '''
if command -v starship >/dev/null 2>&1; then
    _personal_shell_packages=()
    for _personal_package in "${SHELL_PACKAGES[@]}"; do
        [[ "$_personal_package" == starship ]] || _personal_shell_packages+=("$_personal_package")
    done
    SHELL_PACKAGES=("${_personal_shell_packages[@]}")
fi
''' + packages[array_end:]
packages = replace_once(packages,
    'fetch_asset "https://github.com/ryanoasis/nerd-fonts/releases/download/v${NERD_FONTS_VERSION}/JetBrainsMono.zip" "$font_tmp/JetBrainsMono.zip" &\n_pid_jb=$!',
    '# JetBrains Mono is provided by Fedora jetbrains-mono-fonts.')
packages = replace_once(packages, '_jb_status=0\n', '')
packages = replace_once(packages, 'wait "$_pid_jb" || _jb_status=$?\n', '')
font_start = packages.index('if [[ "$_jb_status" -ne 0 ]]; then')
font_end = packages.index('\nfi', font_start) + len('\nfi')
font_block = packages[font_start:font_end]
if 'JetBrainsMono.zip' not in font_block or 'elif ! unzip' not in font_block:
    raise SystemExit("Caelestia JetBrains font installer needs review.")
packages = packages[:font_start] + packages[font_end:]
for font, status in (("Material Symbols", "_ms_status"), ("Cascadia Code", "_cc_status")):
    condition = 'if [[ "$' + status + '" -ne 0 ]]; then'
    packages = replace_once(packages, condition,
        'if [[ "$' + status + '" -eq 125 ]]; then\n    info "Skipped ' + font + ' download."\nel' + condition)
changes[packages_path] = packages

download_path = root / "scripts/lib/download.sh"
download_source = download_path.read_text(encoding="utf-8")
download_source = replace_once(download_source, 'fetch_asset() {', '''# Route public GitHub downloads explicitly while retaining system curl and digest checks.
personal_curl() {
    if declare -F controlled_download >/dev/null; then
        controlled_download curl "$@"
        return $?
    fi
    local curl argument authenticated=0
    local -a arguments=()
    curl="$(system_tool curl)"
    for argument in "$@"; do
        case "$argument" in
            *Authorization:*|*authorization:*|--oauth2-bearer|--user|-u) authenticated=1 ;;
        esac
    done
    for argument in "$@"; do
        if [[ $authenticated == 0 && -n ${FEDORA_GITHUB_PROXY:-} ]]; then
            case "$argument" in
                https://github.com/*|https://raw.githubusercontent.com/*|https://api.github.com/*)
                    argument="${FEDORA_GITHUB_PROXY%/}/$argument" ;;
            esac
        fi
        arguments+=("$argument")
    done
    "$curl" "${arguments[@]}"
}

fetch_asset() {''')
# Replace the two original calls, keeping the helper's system curl invocation intact.
download_source = replace_once(download_source,
    '    "$curl" -fsSL --connect-timeout 10 "$@" "$url" -o "$dest"',
    '    personal_curl -fsSL --connect-timeout 10 "$@" "$url" -o "$dest"')
download_source = replace_once(download_source,
    'release_json="$("$curl" -fsSL "${auth[@]}" "$api" 2>/dev/null || true)"',
    'release_json="$(personal_curl -fsSL "${auth[@]}" "$api" 2>/dev/null || true)"')
changes[download_path] = download_source
control_header = '''
if [[ -n ${FEDORA_CONTROL_STATE:-} && -f "$FEDORA_CONTROL_STATE/network" ]]; then
    export FEDORA_INSTALL_CONTROL="$BUNDLE_DIR/scripts/lib/install-control.sh"
    source "$FEDORA_INSTALL_CONTROL"
    control_initialize
fi
'''
changes[download_path] = replace_once(changes[download_path],
    'CAELESTIA_DOWNLOAD_SOURCED=1', 'CAELESTIA_DOWNLOAD_SOURCED=1\n' + control_header)
privileges_path = root / "scripts/lib/privileges.sh"
privileges = privileges_path.read_text(encoding="utf-8")
privileges = replace_once(privileges, 'CAELESTIA_PRIVILEGES_SOURCED=1',
                          'CAELESTIA_PRIVILEGES_SOURCED=1\n' + control_header)
privileges_start = privileges.index('caelestia_sudo() {')
privileges_end = privileges.index('caelestia_sudo_quiet() {', privileges_start)
privileges_body = replace_once(privileges[privileges_start:privileges_end], '    caelestia_sudo_run "$method" "$@"\n}', '''    if declare -F controlled_dnf_group >/dev/null && [[ ${1:-} == dnf && ${2:-} == install ]]; then
        shift
        controlled_dnf_group "$@"
        return $?
    fi
    caelestia_sudo_run "$method" "$@"
}''')
privileges = privileges[:privileges_start] + privileges_body + privileges[privileges_end:]
changes[privileges_path] = privileges
changes[packages_path] = replace_once(changes[packages_path],
    'release_json="$("$curl" -fsSL "https://api.github.com/repos/Bali10050/Darkly/releases/tags/v${DARKLY_VERSION}" 2>/dev/null || true)"',
    'release_json="$(personal_curl -fsSL "https://api.github.com/repos/Bali10050/Darkly/releases/tags/v${DARKLY_VERSION}" 2>/dev/null || true)"')

deploy_path = root / "scripts/03-deploy-configs.sh"
deploy = deploy_path.read_text(encoding="utf-8")
deploy = replace_once(deploy, 'for config in btop foot kitty micro; do',
                      'for config in btop foot micro; do')
starship_start = deploy.index('if [[ -f "$DOTS_DIR/starship.toml" ]]; then')
starship_end = deploy.index('\ninfo "Deploying bridge files', starship_start)
starship_block = deploy[starship_start:starship_end]
if starship_block.count('cp "$DOTS_DIR/starship.toml"') != 2:
    raise SystemExit("Caelestia Starship configuration deployment needs review.")
deploy = deploy[:starship_start] + '# Starship is configured by fedora-terminal.sh.\n' + deploy[starship_end:]
changes[deploy_path] = deploy

apps_path = root / "scripts/11-optional-apps.sh"
apps = apps_path.read_text(encoding="utf-8")
for line in ('    install_if_missing code visual-studio-code-bin || true\n',
             '    install_if_missing codium vscodium-bin || true\n'):
    apps = replace_once(apps, line, '')
apps = replace_once(apps,
    '        if command -v "$bin" >/dev/null 2>&1; then\n',
    '''        if command -v "$bin" >/dev/null 2>&1; then
            local personal_backup="${BACKUP_DIR:?BACKUP_DIR not set}/editors/$cfgdir/User"
            local personal_file
            mkdir -p "$personal_backup"
            for personal_file in settings.json keybindings.json; do
                if [[ -e "$HOME/.config/$cfgdir/User/$personal_file" ]]; then
                    cp -a -- "$HOME/.config/$cfgdir/User/$personal_file" "$personal_backup/$personal_file"
                fi
            done
''')
changes[apps_path] = apps

menu_path = root / "installer/data/menu.json"
menu = json.loads(menu_path.read_text(encoding="utf-8"))
defaults = {"INSTALL_FISH": False, "DEFAULT_SHELL": "zsh",
            "APPLY_FONTS": False, "SKIP_SYSTEM_UPDATE": True}
found = set()
for section in menu["menu"]:
    for item in section.get("items", []):
        key = item.get("id")
        if key in defaults:
            item["default"] = defaults[key]
            found.add(key)
        if key == "INSTALL_VSCODE":
            item["help"] = "Apply settings and theme to existing VS Code/VSCodium installations."
if found != set(defaults):
    raise SystemExit("Caelestia installer menu needs review.")
changes[menu_path] = json.dumps(menu, ensure_ascii=False, indent=2) + "\n"

# Validate all expected structures before modifying this managed checkout.
for path, content in changes.items():
    path.write_text(content, encoding="utf-8")
CAELESTIA_PY
    cp -- "$FEDORA_INSTALL_CONTROL" "$caelestia_dir/scripts/lib/install-control.sh"
    cp -- "$FEDORA_CONTROL_PY" "$caelestia_dir/scripts/lib/install-control.py"
    for adapted_script in installer/distro/fedora/packages.sh scripts/lib/download.sh scripts/lib/privileges.sh scripts/03-deploy-configs.sh scripts/11-optional-apps.sh; do
        bash -n "$caelestia_dir/$adapted_script"
    done
    printf 'Caelestia 源码和后续维护目录 %s\n' "$caelestia_dir"
    mkdir -p "$backup_dir/before-caelestia"
    : > "$backup_dir/before-caelestia/files.txt"
    for destination in "${ZDOTDIR:-$HOME}/.zshrc" "$HOME/.config/kitty/kitty.conf" "$HOME/.config/starship.toml" "$HOME/.config/fcitx5/profile"; do
        if [[ -f $destination ]]; then
            mkdir -p "$backup_dir/before-caelestia/files$(dirname "$destination")"
            cp -pL -- "$destination" "$backup_dir/before-caelestia/files$destination"
            printf '%s\n' "$destination" >> "$backup_dir/before-caelestia/files.txt"
        fi
    done
    caelestia_login_shell=$(getent passwd "$(id -un)" | cut -d: -f7)
    caelestia_input_method=$(kreadconfig6 --file kwinrc --group Wayland --key InputMethod || true)
    caelestia_restore_pending=1
    trap restore_caelestia_configs EXIT
    # 安装器需要当前桌面用户、会话环境和 TTY。
    if BACKUP_DIR="$backup_dir/caelestia-upstream/$(date +%Y%m%d_%H%M%S)" \
        python3 "$FEDORA_CONTROL_PY" relay sh "$caelestia_dir/install.sh"; then
        restore_caelestia_configs
    else
        installer_status=$?
        restore_caelestia_configs
        die "Caelestia 安装器退出码 $installer_status。终端和输入法入口配置已恢复。"
    fi
}
if [[ ${selected[caelestia]:-0} == 1 ]]; then
    run_component Caelestia install_caelestia
fi

ensure_kde_libraries
[[ ! -d $backup_dir/caelestia-upstream ]] || printf 'Caelestia 桌面配置备份 %s\n' "$backup_dir/caelestia-upstream"
control_summary
cp -- "$FEDORA_CONTROL_STATE/results.tsv" "$backup_dir/install-results.tsv"
step '本次脚本执行完成'
printf '个人配置备份 %s\n' "$backup_dir"
[[ ! -d $backup_dir/terminal ]] || printf '终端配置备份 %s\n' "$backup_dir/terminal"
[[ ! -d $backup_dir/before-caelestia ]] || printf '美化前配置快照 %s\n' "$backup_dir/before-caelestia"
printf '请注销并重新登录，然后打开 Kitty。\n'
