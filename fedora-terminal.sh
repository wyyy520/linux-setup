#!/usr/bin/env bash
# Lightweight Fedora terminal setup. Run as your desktop user.
set -Eeuo pipefail

if [[ ${1:-} == --help || ${1:-} == -h ]]; then
    printf '%s\n' 'Usage: bash fedora-terminal.sh' \
        'Installs Kitty, Zsh, five plugins, Starship Tokyo Night and JetBrains Mono Nerd Font.' \
        'FEDORA_GITHUB_PROXY defaults to https://gh-proxy.org. Set to direct for direct downloads.'
    exit 0
fi
[[ $# == 0 ]] || { printf 'Unknown argument\n' >&2; exit 1; }
[[ -f /etc/fedora-release ]] || { printf 'Please run on Fedora.\n' >&2; exit 1; }
[[ $EUID != 0 ]] || { printf 'Run as your desktop user, without sudo.\n' >&2; exit 1; }
[[ ! -e /run/ostree-booted ]] || { printf 'This script requires a DNF-based Fedora installation.\n' >&2; exit 1; }

config_home=${XDG_CONFIG_HOME:-$HOME/.config}
data_home=${XDG_DATA_HOME:-$HOME/.local/share}
plugin_home=$data_home/fedora-terminal/plugins
proxy=${FEDORA_GITHUB_PROXY-https://gh-proxy.org}
export PATH="$HOME/.local/bin:$PATH"
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
trap 'printf "Setup stopped at line %s. You can rerun this script.\n" "$LINENO" >&2' ERR

github_url() {
    if [[ -z $proxy || $proxy == direct ]]; then
        printf '%s\n' "$1"
    else
        printf '%s/%s\n' "${proxy%/}" "$1"
    fi
}

download() {
    curl --fail --location --retry 3 --connect-timeout 20 \
        --output "$2" "$(github_url "$1")"
}

replace_config() {
    local source=$1 destination=$2 staged
    mkdir -p -- "$(dirname "$destination")"
    if [[ -e $destination || -L $destination ]]; then
        cp -a -- "$destination" "$destination.backup.$(date +%Y%m%d-%H%M%S).$$"
    fi
    staged=$(mktemp "${destination}.tmp.XXXXXX")
    cat -- "$source" > "$staged"
    chmod 644 "$staged"
    mv -f -- "$staged" "$destination"
}

printf '\nInstalling terminal packages...\n'
sudo dnf install -y --setopt=install_weak_deps=False \
    kitty zsh fzf git-core curl ca-certificates fontconfig util-linux-user tar
mkdir -p -- "$plugin_home" "$HOME/.local/bin"

for repository in zsh-users/zsh-completions zsh-users/zsh-autosuggestions \
    zsh-users/zsh-syntax-highlighting Aloxaf/fzf-tab jeffreytse/zsh-vi-mode; do
    name=${repository##*/}
    case $name in
        zsh-completions) entry=src ;;
        fzf-tab) entry=fzf-tab.plugin.zsh ;;
        zsh-vi-mode) entry=zsh-vi-mode.plugin.zsh ;;
        *) entry=$name.zsh ;;
    esac
    # Existing complete checkouts can be reused on slow connections.
    [[ -e $plugin_home/$name/$entry ]] && continue
    git -c credential.helper= -c core.askPass= clone --depth 1 \
        "$(github_url "https://github.com/$repository.git")" "$work/$name"
    [[ -e $work/$name/$entry ]]
    if [[ -e $plugin_home/$name ]]; then
        mv -- "$plugin_home/$name" "$plugin_home/$name.backup.$(date +%s).$$"
    fi
    mv -- "$work/$name" "$plugin_home/$name"
done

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
starship preset tokyo-night -o "$work/starship.toml"

if [[ $(fc-match --format='%{family}' 'JetBrainsMono Nerd Font') != *'JetBrainsMono Nerd Font'* ]]; then
    font_path=patched-fonts/JetBrainsMono/Ligatures/Regular/JetBrainsMonoNerdFont-Regular.ttf
    if ! download "https://raw.githubusercontent.com/ryanoasis/nerd-fonts/master/$font_path" "$work/font.ttf"; then
        printf 'Retrying font download through jsDelivr...\n'
        curl --fail --location --retry 3 --connect-timeout 20 \
            --output "$work/font.ttf" \
            "https://cdn.jsdelivr.net/gh/ryanoasis/nerd-fonts@master/$font_path"
    fi
    [[ $(fc-scan --format='%{family}' "$work/font.ttf") == *'JetBrainsMono Nerd Font'* ]] || {
        printf 'Downloaded font failed validation.\n' >&2
        exit 1
    }
    font_dir=$data_home/fonts/JetBrainsMonoNerdFont
    mkdir -p -- "$font_dir"
    install -m 644 "$work/font.ttf" "$font_dir/JetBrainsMonoNerdFont-Regular.ttf"
    fc-cache -f "$font_dir"
fi

cat > "$work/kitty.conf" <<'KITTY'
font_family JetBrainsMono Nerd Font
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
ZVM_INIT_MODE=sourcing
source "$plugins/zsh-vi-mode/zsh-vi-mode.plugin.zsh"
# Use the integration supplied by the installed fzf version.
if fzf --zsh >/dev/null 2>&1; then
    source <(fzf --zsh)
elif [[ -r /usr/share/fzf/shell/key-bindings.zsh ]]; then
    source /usr/share/fzf/shell/key-bindings.zsh
elif [[ -r /usr/share/fzf/key-bindings.zsh ]]; then
    source /usr/share/fzf/key-bindings.zsh
fi
source "$plugins/fzf-tab/fzf-tab.plugin.zsh"
source "$plugins/zsh-autosuggestions/zsh-autosuggestions.zsh"
ZSH_AUTOSUGGEST_HIGHLIGHT_STYLE='fg=8'
bindkey -M viins '^[[A' up-line-or-search
bindkey -M viins '^[[B' down-line-or-search
alias ls='ls --color=auto'
alias ll='ls -lah'
eval "$(starship init zsh)"
source "$plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh"
ZSH

zsh -n "$work/zshrc"
replace_config "$work/starship.toml" "$config_home/starship.toml"
replace_config "$work/kitty.conf" "$config_home/kitty/kitty.conf"
# Respect a ZDOTDIR already exported by the user's environment.
replace_config "$work/zshrc" "${ZDOTDIR:-$HOME}/.zshrc"
current_shell=$(getent passwd "$(id -un)" | cut -d: -f7)
if [[ $current_shell != /usr/bin/zsh ]]; then
    sudo chsh -s /usr/bin/zsh "$(id -un)"
fi
printf '\nDone. Open Kitty. Log out and back in to apply the default shell everywhere.\n'
printf 'Existing configuration backups have a .backup timestamp suffix.\n'
