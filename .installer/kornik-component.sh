#!/usr/bin/env bash

set -eo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
cd "$root"

restore_neovim() (
    local mode="$1"
    local checkout="${KORNIK_SOURCE_CHECKOUT:?Kornik must provide the Neovim checkout}"
    local scratch
    scratch="$(mktemp -d)"
    trap 'rm -rf -- "$scratch"' EXIT

    if [[ "$mode" == verify ]]; then
        export HOME="$scratch/home"
        export XDG_CONFIG_HOME="$HOME/.config"
        export XDG_DATA_HOME="$HOME/.local/share"
        export XDG_STATE_HOME="$HOME/.local/state"
        export XDG_CACHE_HOME="$HOME/.cache"
        mkdir -p "$XDG_CONFIG_HOME"
        ln -s "$checkout" "$XDG_CONFIG_HOME/${NVIM_APPNAME:-nvim}"
        cd "$scratch"
    fi

    export KORNIK_LAZY_LOCK="$scratch/lazy-lock.json"
    cp "$checkout/lazy-lock.json" "$KORNIK_LAZY_LOCK"
    nvim --headless -i NONE -n -u "$root/.installer/kornik-neovim.lua" \
        '+KornikRestore' '+qa!'
)

case "${1:-}" in
    fish-verify)
        fish --no-config --no-execute "${KORNIK_SOURCE_CHECKOUT:?}/config.fish"
        ;;
    neovim-verify) restore_neovim verify ;;
    neovim-restore) restore_neovim restore ;;
    runtime-tools)
        # shellcheck source=install
        source "$root/install"
        post_install
        ;;
    *)
        printf 'Usage: %s fish-verify|neovim-verify|neovim-restore|runtime-tools\n' "$0" >&2
        exit 2
        ;;
esac
