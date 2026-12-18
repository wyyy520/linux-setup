#!/usr/bin/env bash
# Sourced by the installers after Python, curl and util-linux are available.
control_initialize() {
    if [[ -z ${FEDORA_CONTROL_STATE:-} || ! -f $FEDORA_CONTROL_STATE/network ]]; then
        FEDORA_CONTROL_STATE=$(mktemp -d "${TMPDIR:-/tmp}/fedora-downloads-XXXXXXXX")
        control_owner_pid=$BASHPID
        export FEDORA_CONTROL_STATE
        printf '%s\n' "${1:-direct}" > "$FEDORA_CONTROL_STATE/network"
        : > "$FEDORA_CONTROL_STATE/results.tsv"
    fi
    export FEDORA_GITHUB_PROXY=${FEDORA_GITHUB_PROXY:-https://gh-proxy.org}
    [[ $FEDORA_GITHUB_PROXY == https://* && $FEDORA_GITHUB_PROXY != *[$'\r\n\t @?#']* ]] || {
        printf 'Invalid FEDORA_GITHUB_PROXY URL\n' >&2
        return 1
    }
    export FEDORA_CONTROL_PY="$(dirname "$FEDORA_INSTALL_CONTROL")/install-control.py"
    if [[ ! -f $FEDORA_CONTROL_STATE/bin/network-command ]]; then
        mkdir -p "$FEDORA_CONTROL_STATE/bin"
        cat > "$FEDORA_CONTROL_STATE/bin/network-command" <<'CONTROL_WRAPPER'
#!/usr/bin/env bash
set -euo pipefail
tool=${0##*/}
if [[ $tool == git ]]; then
    case " $* " in
        *' clone '*|*' fetch '*|*' pull '*|*' submodule update '*) ;;
        *) exec /usr/bin/git "$@" ;;
    esac
fi
exec python3 "$FEDORA_CONTROL_PY" "$tool" "$@"
CONTROL_WRAPPER
        chmod 755 "$FEDORA_CONTROL_STATE/bin/network-command"
        for tool in curl wget git; do
            ln -s network-command "$FEDORA_CONTROL_STATE/bin/$tool"
        done
    fi
    export PATH="$FEDORA_CONTROL_STATE/bin:$PATH"
}

controlled_download() {
    local result=0
    python3 "$FEDORA_CONTROL_PY" "$@" || result=$?
    if [[ $result == 125 ]]; then
        # Stop this component even when an upstream caller uses `if` or `||`.
        exit 125
    fi
    return "$result"
}

git() {
    case " $* " in
        *' clone '*|*' fetch '*|*' pull '*|*' submodule update '*)
            controlled_download git "$@" ;;
        *) command git "$@" ;;
    esac
}

controlled_dnf() {
    local argument rpm_file result=0
    local -a arguments=() local_rpms=()
    for argument in "$@"; do
        if [[ $argument == https://*.rpm ]]; then
            rpm_file=$(mktemp "$FEDORA_CONTROL_STATE/package-XXXXXXXX.rpm")
            controlled_download curl --fail --location --output "$rpm_file" "$argument"
            local_rpms+=("$rpm_file")
            argument=$rpm_file
        fi
        arguments+=("$argument")
    done
    # Split downloading from the transaction so q/s only interrupts download work.
    if [[ ${FEDORA_CONTROL_RELAY:-0} == 1 ]]; then
        command sudo -n -v
    else
        command sudo -v
    fi
    controlled_download dnf "${arguments[@]}" || return $?
    printf '\nApplying downloaded RPM packages. Waiting for the transaction to finish.\n'
    python3 "$FEDORA_CONTROL_PY" dnf-apply "${arguments[@]}" || result=$?
    if (( ${#local_rpms[@]} )); then rm -f -- "${local_rpms[@]}"; fi
    return "$result"
}

controlled_dnf_group() {
    local argument package failed=0
    local -a options=() packages=()
    for argument in "$@"; do
        case $argument in
            install|-*) options+=("$argument") ;;
            *) packages+=("$argument") ;;
        esac
    done
    touch "$FEDORA_CONTROL_STATE/skipped-rpms"
    for package in "${packages[@]}"; do
        if grep -Fxq -- "$package" "$FEDORA_CONTROL_STATE/skipped-rpms"; then continue; fi
        if rpm -q "$package" >/dev/null 2>&1; then continue; fi
        run_component "Caelestia/$package" controlled_dnf "${options[@]}" "$package"
        case $LAST_COMPONENT_STATUS in
            125) printf '%s\n' "$package" >> "$FEDORA_CONTROL_STATE/skipped-rpms" ;;
            0) ;;
            *) failed=1 ;;
        esac
    done
    return "$failed"
}

sudo() {
    if [[ ${1:-} == dnf && ${2:-} == install ]]; then
        shift
        controlled_dnf "$@"
    else
        command sudo "$@"
    fi
}

run_component() {
    local component_name=$1 component_function=$2 variable declaration status
    shift 2
    local worker
    worker=$(mktemp "$FEDORA_CONTROL_STATE/component-XXXXXXXX.sh")
    # A fresh Bash retains errexit even while this parent checks its exit code.
    # Only ordinary variables are copied. Bash's readonly and dynamic state stays local.
    {
        printf 'set -Eeuo pipefail\n'
        while IFS= read -r variable; do
            case $variable in
                BASH*|EUID|UID|PPID|SHELLOPTS|BASHOPTS|FUNCNAME|DIRSTACK|GROUPS|PIPESTATUS|_|component_*|worker|variable|declaration|status) continue ;;
            esac
            declaration=$(declare -p "$variable" 2>/dev/null) || continue
            local flags=${declaration#declare }
            [[ ${flags%% *} != *r* ]] || continue
            printf '%s\n' "$declaration"
        done < <(compgen -v)
        declare -f
        printf 'trap '\''exit $? '\'' ERR\n'
        printf '%q ' "$component_function" "$@"
        printf '\n'
    } > "$worker"
    if bash "$worker"; then status=0; else status=$?; fi
    rm -f -- "$worker"
    if [[ $status == 130 || $status == 143 ]]; then exit "$status"; fi
    case $status in
        0) printf 'installed\t%s\n' "$component_name" ;;
        125) printf 'skipped\t%s\n' "$component_name" ;;
        *) printf 'failed(%s)\t%s\n' "$status" "$component_name" ;;
    esac | tee -a "$FEDORA_CONTROL_STATE/results.tsv"
    LAST_COMPONENT_STATUS=$status
}

control_summary() {
    printf '\nInstallation results\n'
    cat "$FEDORA_CONTROL_STATE/results.tsv"
}

control_cleanup() {
    if [[ ${control_owner_pid:-} == "$BASHPID" && -n ${FEDORA_CONTROL_STATE:-} ]]; then
        if [[ -n ${backup_dir:-} && -d $backup_dir ]]; then
            cp -- "$FEDORA_CONTROL_STATE/results.tsv" "$backup_dir/install-results.tsv" || true
        fi
        rm -rf -- "$FEDORA_CONTROL_STATE"
    fi
}
