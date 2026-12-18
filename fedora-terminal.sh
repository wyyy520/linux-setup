#!/usr/bin/env bash
# Lightweight Fedora terminal setup. Run as your desktop user.
set -Eeuo pipefail

cn_mode=0
case ${1:-} in
    --cn) cn_mode=1; shift ;;
    --help|-h)
        printf '%s\n' 'Usage: bash fedora-terminal.sh [--cn]' \
            'Installs Kitty, Zsh, five plugins and Starship Tokyo Night. Installs JetBrains Mono through DNF.' \
            'Automatically uses a GitHub proxy if direct access fails. --cn forces the proxy.'
        exit 0 ;;
esac
[[ $# == 0 ]] || { printf 'Unknown argument\n' >&2; exit 1; }
[[ -f /etc/fedora-release ]] || { printf 'Please run on Fedora.\n' >&2; exit 1; }
[[ $EUID != 0 ]] || { printf 'Run as your desktop user, without sudo.\n' >&2; exit 1; }
[[ ! -e /run/ostree-booted ]] || { printf 'This script requires a DNF-based Fedora installation.\n' >&2; exit 1; }

config_home=${XDG_CONFIG_HOME:-$HOME/.config}
data_home=${XDG_DATA_HOME:-$HOME/.local/share}
plugin_home=$data_home/fedora-terminal/plugins
proxy=direct
export PATH="$HOME/.local/bin:$PATH"
work=$(mktemp -d)
trap 'if declare -F control_cleanup >/dev/null; then control_cleanup; fi; rm -rf -- "$work"' EXIT
trap 'status=$?; printf "Setup stopped at line %s, exit status %s. You can rerun this script.\n" "$LINENO" "$status" >&2; exit "$status"' ERR
state_dir=${XDG_STATE_HOME:-$HOME/.local/state}/fedora-terminal
mkdir -p "$state_dir"
command -v flock >/dev/null || sudo dnf install -y util-linux
exec 7>"$state_dir/setup.lock"
flock -n 7 || { printf 'Another terminal setup is running.\n' >&2; exit 1; }
backup_dir=${FEDORA_TERMINAL_BACKUP_DIR:-$(mktemp -d "$state_dir/backup-$(date +%Y%m%d-%H%M%S)-XXXXXX")}
mkdir -p "$backup_dir"
printf 'Configuration backups %s\n' "$backup_dir"

github_url() {
    if [[ -z $proxy || $proxy == direct ]]; then
        printf '%s\n' "$1"
    else
        printf '%s/%s\n' "${proxy%/}" "$1"
    fi
}

download() {
    if declare -F controlled_download >/dev/null; then
        controlled_download curl --fail --location --retry 3 --connect-timeout 20 \
            --output "$2" "$1"
        return $?
    fi
    /usr/bin/curl --fail --location --retry 3 --connect-timeout 20 \
        --output "$2" "$(github_url "$1")"
}

replace_config() {
    local source=$1 destination=$2 staged
    mkdir -p -- "$(dirname "$destination")"
    if [[ -e $destination || -L $destination ]]; then
        mkdir -p -- "$backup_dir/files$(dirname "$destination")"
        cp -a -- "$destination" "$backup_dir/files$destination"
        printf '%s\t%s\n' "$destination" "$backup_dir/files$destination" >> "$backup_dir/manifest.tsv"
    fi
    staged=$(mktemp "${destination}.tmp.XXXXXX")
    cat -- "$source" > "$staged"
    chmod 644 "$staged"
    mv -fT -- "$staged" "$destination"
}

printf '\nInstalling terminal packages...\n'
bootstrap_packages() {
    local package repo path
    local -a missing=() options=()
    for package in "$@"; do
        if ! rpm -q "$package" >/dev/null 2>&1; then missing+=("$package"); fi
    done
    if (( ${#missing[@]} == 0 )); then return 0; fi
    if (( cn_mode )); then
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
bootstrap_packages git-core curl ca-certificates python3 util-linux util-linux-user tar
mkdir -p -- "$plugin_home" "$HOME/.local/bin"

if (( ! cn_mode )); then
    for probe_url in \
        https://raw.githubusercontent.com/wyyy520/linux-setup/main/fedora-terminal.sh \
        https://github.com/starship/starship; do
        if ! /usr/bin/curl -fsSL --connect-timeout 5 --max-time 12 \
            --output /dev/null "$probe_url"; then
            cn_mode=1
            printf 'GitHub direct access failed. Enabling download proxy.\n'
            break
        fi
    done
fi
if (( cn_mode )); then
    proxy=${FEDORA_GITHUB_PROXY:-https://gh-proxy.org}
    proxy=${proxy%/}
    [[ $proxy == https://* && $proxy != *[$'\r\n\t @?#']* ]] || {
        printf 'FEDORA_GITHUB_PROXY must be an HTTPS proxy URL.\n' >&2; exit 1;
    }
    printf 'GitHub download proxy %s\n' "$proxy"
fi

if [[ -z ${FEDORA_INSTALL_CONTROL:-} ]]; then
    control_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
    if [[ ! -f $control_dir/install-control.sh || ! -f $control_dir/install-control.py ]]; then
        control_dir="$work/controls"
        mkdir -p "$control_dir"
        for control_file in install-control.sh install-control.py; do
            download "https://raw.githubusercontent.com/wyyy520/linux-setup/main/$control_file" "$control_dir/$control_file"
        done
    fi
    export FEDORA_INSTALL_CONTROL="$control_dir/install-control.sh"
fi
bash -n "$FEDORA_INSTALL_CONTROL"
python3 -c 'import ast,sys; ast.parse(open(sys.argv[1]).read())' "$(dirname "$FEDORA_INSTALL_CONTROL")/install-control.py"
source "$FEDORA_INSTALL_CONTROL"
initial_network=direct
(( ! cn_mode )) || initial_network=cn
control_initialize "$initial_network"

install_terminal_package() { sudo dnf install -y --setopt=install_weak_deps=False "$1"; }
for package in kitty zsh fzf jetbrains-mono-fonts; do
    run_component "$package" install_terminal_package "$package"
done

install_plugin() {
    local repository=$1 name entry
    name=${repository##*/}
    case $name in
        zsh-completions) entry=src ;;
        fzf-tab) entry=fzf-tab.plugin.zsh ;;
        zsh-vi-mode) entry=zsh-vi-mode.plugin.zsh ;;
        *) entry=$name.zsh ;;
    esac
    # Existing complete checkouts can be reused on slow connections.
    [[ -e $plugin_home/$name/$entry ]] && return 0
    git -c credential.helper= -c core.askPass= clone --depth 1 \
        "https://github.com/$repository.git" "$work/$name"
    [[ -e $work/$name/$entry ]]
    if [[ -e $plugin_home/$name || -L $plugin_home/$name ]]; then
        mkdir -p "$backup_dir/plugins"
        mv -- "$plugin_home/$name" "$backup_dir/plugins/$name"
    fi
    mv -- "$work/$name" "$plugin_home/$name"
}
for repository in zsh-users/zsh-completions zsh-users/zsh-autosuggestions \
    zsh-users/zsh-syntax-highlighting Aloxaf/fzf-tab jeffreytse/zsh-vi-mode; do
    run_component "${repository##*/}" install_plugin "$repository"
done

install_starship() {
if ! command -v starship >/dev/null 2>&1; then
    case $(uname -m) in
        x86_64) target=x86_64-unknown-linux-musl ;;
        aarch64) target=aarch64-unknown-linux-musl ;;
        *) printf 'Unsupported CPU architecture\n' >&2; exit 1 ;;
    esac
    download "https://github.com/starship/starship/releases/latest/download/starship-$target.tar.gz" "$work/starship.tar.gz"
    tar -xzf "$work/starship.tar.gz" -C "$work" starship
    install -m 755 "$work/starship" "$HOME/.local/bin/starship"
fi
if command -v starship >/dev/null; then
    starship preset tokyo-night -o "$work/starship.toml"
fi

}
run_component Starship install_starship

cat > "$work/kitty.conf" <<'KITTY'
font_family JetBrains Mono
font_size 15.0
bold_font auto
italic_font auto
bold_italic_font auto
shell /usr/bin/zsh --login
background #1a1b26
foreground #c0caf5
cursor #c0caf5
selection_background #283457
selection_foreground #c0caf5
color0 #15161e
color1 #f7768e
color2 #9ece6a
color3 #e0af68
color4 #7aa2f7
color5 #bb9af7
color6 #7dcfff
color7 #a9b1d6
color8 #414868
color9 #f7768e
color10 #9ece6a
color11 #e0af68
color12 #7aa2f7
color13 #bb9af7
color14 #7dcfff
color15 #c0caf5
window_padding_width 8
enable_audio_bell no
KITTY

cat > "$work/zshrc" <<'ZSH'
export PATH="$HOME/.local/bin:$PATH"
export TERMINAL=kitty
export STARSHIP_CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}/starship.toml"
typeset -U path fpath
plugins="${XDG_DATA_HOME:-$HOME/.local/share}/fedora-terminal/plugins"
cache="${XDG_CACHE_HOME:-$HOME/.cache}/zsh"
mkdir -p "$cache"
HISTFILE="$cache/history"
HISTSIZE=20000
SAVEHIST=20000
setopt HIST_IGNORE_DUPS HIST_IGNORE_SPACE SHARE_HISTORY AUTO_CD INTERACTIVE_COMMENTS
fpath=("$plugins/zsh-completions/src" $fpath)
autoload -Uz compinit
compinit -d "$cache/zcompdump"
zstyle ':completion:*' matcher-list 'm:{a-z}={A-Z}'
zstyle ':completion:*' menu no
zstyle ':completion:*' list-colors "${(s.:.)LS_COLORS}"
bindkey -v
ZVM_INIT_MODE=sourcing
[[ -r "$plugins/zsh-vi-mode/zsh-vi-mode.plugin.zsh" ]] && source "$plugins/zsh-vi-mode/zsh-vi-mode.plugin.zsh"
# Use the integration supplied by the installed fzf version.
if command -v fzf >/dev/null && fzf --zsh >/dev/null 2>&1; then
    source <(fzf --zsh)
elif [[ -r /usr/share/fzf/shell/key-bindings.zsh ]]; then
    source /usr/share/fzf/shell/key-bindings.zsh
elif [[ -r /usr/share/fzf/key-bindings.zsh ]]; then
    source /usr/share/fzf/key-bindings.zsh
fi
[[ -r "$plugins/fzf-tab/fzf-tab.plugin.zsh" ]] && source "$plugins/fzf-tab/fzf-tab.plugin.zsh"
[[ -r "$plugins/zsh-autosuggestions/zsh-autosuggestions.zsh" ]] && source "$plugins/zsh-autosuggestions/zsh-autosuggestions.zsh"
ZSH_AUTOSUGGEST_HIGHLIGHT_STYLE='fg=8'
bindkey -M viins '^[[A' up-line-or-search
bindkey -M viins '^[[B' down-line-or-search
alias ls='ls --color=auto'
alias ll='ls -lah'
if command -v starship >/dev/null; then
    eval "$(starship init zsh)"
fi
[[ -r "$plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh" ]] && source "$plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh"
ZSH

if command -v zsh >/dev/null; then zsh -n "$work/zshrc"; fi
if [[ -f $work/starship.toml ]]; then
    replace_config "$work/starship.toml" "$config_home/starship.toml"
fi
replace_config "$work/kitty.conf" "$config_home/kitty/kitty.conf"
# Respect a ZDOTDIR already exported by the user's environment.
replace_config "$work/zshrc" "${ZDOTDIR:-$HOME}/.zshrc"
current_shell=$(getent passwd "$(id -un)" | cut -d: -f7)
if [[ $current_shell != /usr/bin/zsh ]] && command -v zsh >/dev/null; then
    sudo chsh -s /usr/bin/zsh "$(id -un)"
fi
printf '\nDone. Open Kitty. Log out and back in to apply the default shell everywhere.\n'
printf 'Configuration backups %s\n' "$backup_dir"
control_summary
cp -- "$FEDORA_CONTROL_STATE/results.tsv" "$backup_dir/install-results.tsv"
