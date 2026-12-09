#!/usr/bin/env bash

mac_installer_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
# shellcheck source=.installer/profile.sh
source "$mac_installer_root/.installer/profile.sh"

plan_packages() {
    resolve_profile "$mac_installer_root" || return
    profile_selection
}

install_packages() {
    _apply_homebrew_packages install || return
    _use_brew_path
}

upgrade_packages() {
    _apply_homebrew_packages upgrade
}

_apply_homebrew_packages() (
    set -o pipefail
    local action="$1"
    resolve_profile "$mac_installer_root" || return

    local revision applied_revision profile_cask_skips applied_cask_skips temporary=
    local bundle_options=()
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
    profile_cask_skips="$(read_profile_cask_skips)" || return
    revision="$(profile_revision "$profile_cask_skips")" || return
    export DOTFILES_PROFILE="$selected_profile"
    export HOMEBREW_NO_INSTALL_CLEANUP=1
    if [[ -n "$profile_cask_skips" ]]; then
        export HOMEBREW_BUNDLE_CASK_SKIP="${HOMEBREW_BUNDLE_CASK_SKIP:+$HOMEBREW_BUNDLE_CASK_SKIP }$profile_cask_skips"
    fi
    _install_brew || return
    if [[ "$action" == upgrade ]]; then
        unset HOMEBREW_BUNDLE_NO_UPGRADE
        brew update || return
    else
        bundle_options+=(--no-upgrade)
    fi
    local manifest
    for manifest in "$base_brewfile" "$profile_brewfile"; do
        brew bundle install "${bundle_options[@]}" "--file=$manifest" || return
    done

    applied_cask_skips="$(read_profile_cask_skips)" || return
    applied_revision="$(profile_revision "$applied_cask_skips")" || return
    if [[ "$applied_revision" != "$revision" ]]; then
        profile_error 'A manifest or cask exclusion list changed during installation. Retry to record the applied revision.'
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
    if [[ $# -gt 1 ]]; then
        printf 'Usage: install_mac.sh [--dry-run|--upgrade]\n' >&2
        exit 2
    fi
    case "${1:-}" in
        '') install_packages ;;
        --dry-run) plan_packages ;;
        --upgrade) upgrade_packages ;;
        *) printf 'Usage: install_mac.sh [--dry-run|--upgrade]\n' >&2; exit 2 ;;
    esac
fi
