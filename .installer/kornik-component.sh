#!/usr/bin/env bash

set -eo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
cd "$root"

initialize_source() {
    local source_path="$1"
    if [[ -e "$source_path/.git" ]]; then
        return
    fi
    git submodule sync -- "$source_path"
    git submodule update --init --checkout -- "$source_path"
}

case "${1:-}" in
    fish-source) initialize_source config/fish ;;
    neovim-source) initialize_source config/nvim ;;
    runtime-tools)
        # shellcheck source=install
        source "$root/install"
        post_install
        ;;
    *)
        printf 'Usage: %s fish-source|neovim-source|runtime-tools\n' "$0" >&2
        exit 2
        ;;
esac
