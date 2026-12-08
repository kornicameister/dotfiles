#!/usr/bin/env bash

mac_installer_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
# shellcheck source=.installer/profile.sh
source "$mac_installer_root/.installer/profile.sh"

install_packages() (
    set -o pipefail
    resolve_profile "$mac_installer_root" || return
    if [[ "${1:-}" == --dry-run ]]; then
        profile_selection
        return
    fi

    local revision applied_revision formula temporary=
    umask 077
    mkdir -p "$profile_state_dir" || return
    if ! mkdir "$profile_state_dir/homebrew.lock" 2>/dev/null; then
        profile_error "Homebrew apply lock exists at $profile_state_dir/homebrew.lock. Retry after the other installer finishes."
        return 1
    fi
    trap '[[ -z "$temporary" ]] || rm -f "$temporary"; rmdir "$profile_state_dir/homebrew.lock"' EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    if [[ -L "$profile_state_dir/homebrew.tsv" || ( -e "$profile_state_dir/homebrew.tsv" && ! -f "$profile_state_dir/homebrew.tsv" ) ]]; then
        profile_error "Homebrew state must be a regular file at $profile_state_dir/homebrew.tsv."
        return 1
    fi
    revision="$(profile_revision)" || return
    export DOTFILES_PROFILE="$selected_profile"
    export HOMEBREW_NO_INSTALL_CLEANUP=1
    _install_brew || return
    if [[ "${1:-}" == --upgrade ]]; then
        brew update || return
        brew bundle install "--file=$base_brewfile" || return
        brew bundle install "--file=$profile_brewfile" || return
    else
        brew bundle install --no-upgrade "--file=$base_brewfile" || return
        brew bundle install --no-upgrade "--file=$profile_brewfile" || return
    fi
    for formula in "$mac_installer_root"/brew_formula/*.rb; do
        [[ -f "$formula" ]] || continue
        brew install --formula "$formula" || return
    done

    applied_revision="$(profile_revision)" || return
    if [[ "$applied_revision" != "$revision" ]]; then
        profile_error 'A manifest changed during installation. Retry to record the applied revision.'
        return 1
    fi
    temporary="$(mktemp "$profile_state_dir/homebrew.XXXXXX")" || return
    printf '%s\t%s\n' "$selected_profile" "$revision" > "$temporary" || return
    mv -f "$temporary" "$profile_state_dir/homebrew.tsv"
)

_install_brew() {
    if ! command -v brew >/dev/null; then
        if [[ ! -x /opt/homebrew/bin/brew && ! -x /usr/local/bin/brew ]]; then
            curl -fsSL https://raw.githubusercontent.com/Homebrew/install/master/install.sh | bash || return
        fi
        _use_brew_path
    fi
}

_use_brew_path() {
    if ! command -v brew >/dev/null; then
        if [[ -x /opt/homebrew/bin/brew ]]; then
            export PATH="/opt/homebrew/bin:$PATH"
        elif [[ -x /usr/local/bin/brew ]]; then
            export PATH="/usr/local/bin:$PATH"
        fi
        command -v brew >/dev/null || profile_error 'Homebrew is unavailable after bootstrap.'
    fi
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    case "${1:-}" in
        ''|--dry-run|--upgrade) [[ $# -le 1 ]] || exit 2; install_packages "$@" ;;
        *) printf 'Usage: install_mac.sh [--dry-run|--upgrade]\n' >&2; exit 2 ;;
    esac
fi
