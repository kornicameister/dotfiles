#!/usr/bin/env bash
set -euo pipefail

kornik="${1:?pass the path to the Kornik binary}"
lazy_remote="${2:?pass a local Lazy.nvim repository containing the pinned commit}"
installer="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.installer" && pwd -P)"
root="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$root"' EXIT
export HOME="$root/home" XDG_CONFIG_HOME="$root/home/.config" XDG_DATA_HOME="$root/home/.local/share"
export XDG_STATE_HOME="$root/home/.local/state" XDG_CACHE_HOME="$root/home/.cache"
export GIT_CONFIG_GLOBAL="$root/gitconfig" GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=Fixture GIT_AUTHOR_EMAIL=fixture@example.invalid
export GIT_COMMITTER_NAME="$GIT_AUTHOR_NAME" GIT_COMMITTER_EMAIL="$GIT_AUTHOR_EMAIL"
unset NVIM_APPNAME

mkdir "$HOME"
lazy_pin=306a05526ada86a7b30af95c5cc81ffba93fef97
git -C "$lazy_remote" cat-file -e "$lazy_pin^{commit}"
git config --global url."file://$lazy_remote".insteadOf https://github.com/folke/lazy.nvim.git

plugin="$root/plugin"
git init -q -b main "$plugin"
mkdir "$plugin/doc"
printf "No Vim help tags here.\n" > "$plugin/doc/README.md"
git -C "$plugin" add doc
git -C "$plugin" commit -qm first
first="$(git -C "$plugin" rev-parse HEAD)"
git -C "$plugin" commit -qm second --allow-empty
second="$(git -C "$plugin" rev-parse HEAD)"
export KORNIK_FIXTURE_PLUGIN_URL="file://$plugin"

source="$root/configuration"
config="$root/dotfiles"
mkdir "$config"
git init -q -b main "$source"
cat > "$source/init.lua" <<'LUA'
require('lazy').setup({
  { 'folke/lazy.nvim' },
  { name = 'fixture-plugin', url = vim.env.KORNIK_FIXTURE_PLUGIN_URL, lazy = true },
}, { git = { filter = false }, install = { colorscheme = { 'default' } } })
LUA
lock() {
    cat > "$source/lazy-lock.json" <<JSON
{ "lazy.nvim": { "branch": "main", "commit": "$lazy_pin" },
  "fixture-plugin": { "branch": "main", "commit": "$1" } }
JSON
    git -C "$source" add .
    git -C "$source" commit -qm "pin plugin at $1"
}
lock "$first"
initial="$(git -C "$source" rev-parse HEAD)"
lock "$second"
latest="$(git -C "$source" rev-parse HEAD)"
cat > "$config/kornik.toml" <<TOML
[[components]]
name = "neovim"
source = "git+file://$source#main"
links = [{ source = ".", target = ".config/nvim" }]
verify = [["$installer/kornik-component.sh", "neovim-verify"]]
apply = [["$installer/kornik-component.sh", "neovim-restore"]]
upgrade = [["$installer/kornik-component.sh", "neovim-restore"]]
TOML
printf '[pins]\nneovim = "%s"\n' "$initial" > "$config/kornik.lock.toml"

run() { "$kornik" --repo "$config" "$@" --component neovim; }
assert_restored() {
    local revision="$1" plugin_pin="$2"
    local checkout="$HOME/.config/nvim"
    [[ "$(git -C "$XDG_DATA_HOME/nvim/lazy/fixture-plugin" rev-parse HEAD)" == "$plugin_pin" ]]
    [[ "$(git -C "$XDG_DATA_HOME/nvim/lazy/lazy.nvim" rev-parse HEAD)" == "$lazy_pin" ]]
    [[ "$(git -C "$checkout" rev-parse HEAD)" == "$revision" ]]
    [[ -z "$(git -C "$checkout" status --porcelain)" ]]
    git -C "$source" show "$revision:lazy-lock.json" | cmp - "$checkout/lazy-lock.json"
}

run apply
assert_restored "$initial" "$first"
run apply
assert_restored "$initial" "$first"
run sync
assert_restored "$initial" "$first"
run upgrade
assert_restored "$latest" "$second"
grep -Fx "neovim = \"$latest\"" "$config/kornik.lock.toml"
