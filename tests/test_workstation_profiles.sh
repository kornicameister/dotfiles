#!/usr/bin/env bash
set -euo pipefail

source_root="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)}"
fixture="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$fixture"' EXIT
root="$fixture/checkout"
mkdir -p "$root/.installer" "$root/bin"
cp -p "$source_root/.installer/"{profile.sh,install_mac.sh} "$root/.installer/"
cp -p "$source_root/bin/dotfiles-profile" "$root/bin/"
cd "$fixture"
export HOME="$fixture/home" XDG_CONFIG_HOME="$fixture/config with spaces" XDG_STATE_HOME="$fixture/state"
export DOTFILES_BREW_BASE="$fixture/shared Brewfile" BREW_CALLS="$fixture/brew.calls"
export PATH="$fixture/bin:$PATH"
mkdir -p "$fixture/bin" "$HOME" "$XDG_CONFIG_HOME/dotfiles/profiles/"{alpha,beta}
profile_config="$XDG_CONFIG_HOME/dotfiles"
alpha="$profile_config/profiles/alpha/Brewfile"
beta="$profile_config/profiles/beta/Brewfile"
printf '# shared synthetic manifest\n' > "$DOTFILES_BREW_BASE"
printf '# alpha synthetic manifest\n' > "$alpha"
printf '# beta synthetic manifest\n' > "$beta"

cat > "$fixture/bin/ioreg" <<'STUB'
#!/usr/bin/env bash
printf '    "IOPlatformUUID" = "%s"\n' "$TEST_UUID"
STUB
cat > "$fixture/bin/brew" <<'STUB'
#!/usr/bin/env bash
printf '%s\t%s\t%s\t%s\n' "${DOTFILES_PROFILE:-}" "$1" "$2" "${4:-${3:-}}" >> "$BREW_CALLS"
if [[ "$1" == bundle && "$2" == install ]]; then
    printf '%s\t%s\n' "${DOTFILES_PROFILE:-}" "${HOMEBREW_BUNDLE_CASK_SKIP:-}" >> "$BREW_CALLS.skips"
fi
[[ -z "${FAIL_MANIFEST:-}" || "${4:-}" != "$FAIL_MANIFEST" ]]
STUB
cat > "$fixture/bin/uname" <<'STUB'
#!/usr/bin/env bash
printf 'Darwin\n'
STUB
chmod +x "$fixture/bin/"*
first=11111111-2222-3333-4444-555555555555
second=aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee
fingerprint() { printf '%s' "$1" | tr '[:lower:]' '[:upper:]' | shasum -a 256 | cut -d ' ' -f 1; }
printf '%s\talpha\n%s\tbeta\n' "$(fingerprint "$first")" "$(fingerprint "$second")" > "$profile_config/profile-map.tsv"

assert_equal() {
    if [[ "$1" != "$2" ]]; then
        printf 'Expected [%s], got [%s]\n' "$1" "$2" >&2
        exit 1
    fi
}

export TEST_UUID="$first"
assert_equal alpha "$("$root/bin/dotfiles-profile")"
assert_equal alpha "$("$root/bin/dotfiles-profile" exec -- sh -c 'printf "%s" "$DOTFILES_PROFILE"')"
"$root/.installer/install_mac.sh" --dry-run > "$fixture/plan"
grep -Fx $'profile\talpha' "$fixture/plan"
grep -Fx "$(printf 'profile_brewfile\t%s' "$alpha")" "$fixture/plan"
[[ ! -e "$BREW_CALLS" && ! -e "$XDG_STATE_HOME" ]]

"$root/.installer/install_mac.sh"
first_status="$("$root/bin/dotfiles-profile" status)"
printf '%s\n' "$first_status" | grep -Ex $'last_success_revision\t[0-9a-f]{64}'
printf '%s\n' "$first_status" | grep -Fx $'last_success_profile\talpha'
assert_equal "$(printf 'alpha\tbundle\tinstall\t--file=%s\nalpha\tbundle\tinstall\t--file=%s' "$DOTFILES_BREW_BASE" "$alpha")" "$(head -n 2 "$BREW_CALLS")"

export TEST_UUID="$second"
assert_equal beta "$("$root/bin/dotfiles-profile")"
if FAIL_MANIFEST="--file=$beta" "$root/.installer/install_mac.sh"; then
    echo 'Expected failed bundle to fail the Homebrew step' >&2
    exit 1
fi
printf '%s\n' "$("$root/bin/dotfiles-profile" status)" | grep -Fx $'last_success_profile\talpha'
"$root/.installer/install_mac.sh"
second_status="$("$root/bin/dotfiles-profile" status)"
printf '%s\n' "$second_status" | grep -Fx $'last_success_profile\tbeta'
[[ "$(printf '%s\n' "$first_status" | tail -n 1)" != "$(printf '%s\n' "$second_status" | tail -n 1)" ]]
if grep -E $'\t(cleanup|uninstall|upgrade)\t' "$BREW_CALLS"; then
    echo "Expected profile apply to preserve previous packages" >&2
    exit 1
fi

calls="$(cat "$BREW_CALLS")"
missing="$beta"
mv "$missing" "$fixture/missing"
if "$root/.installer/install_mac.sh" > "$fixture/error" 2>&1; then
    echo 'Expected missing profile manifest to stop the installer' >&2
    exit 1
fi
grep -F 'Profile Brewfile' "$fixture/error"
mv "$fixture/missing" "$missing"
export TEST_UUID=99999999-8888-7777-6666-555555555555
if "$root/.installer/install_mac.sh" > "$fixture/error" 2>&1; then
    echo 'Expected unregistered workstation to stop the installer' >&2
    exit 1
fi
grep -F 'Unregistered workstation' "$fixture/error"
assert_equal "$calls" "$(cat "$BREW_CALLS")"

export TEST_UUID="$first"
cp "$DOTFILES_BREW_BASE" "$profile_config/Brewfile"
env -u DOTFILES_BREW_BASE "$root/bin/dotfiles-profile" plan |
    grep -Fx "$(printf 'base_brewfile\t%s' "$profile_config/Brewfile")"
"$root/bin/dotfiles-profile" plan |
    grep -Fx "$(printf 'base_brewfile\t%s' "$DOTFILES_BREW_BASE")"

project="$fixture/second-checkout"
mkdir -p "$project"
cp -R "$root/.installer" "$root/bin" "$project"
mkdir -p "$project/profiles/project-only"
printf '%s\tproject-only\n' "$(fingerprint "$first")" > "$project/profiles/profile-map.tsv"
printf '# checkout-local shared manifest\n' > "$project/profiles/Brewfile"
printf '# checkout-local profile manifest\n' > "$project/profiles/project-only/Brewfile"
assert_equal project-only "$(env -u DOTFILES_BREW_BASE "$project/bin/dotfiles-profile")"
env -u DOTFILES_BREW_BASE "$project/bin/dotfiles-profile" plan |
    grep -Fx "$(printf 'base_brewfile\t%s' "$project/profiles/Brewfile")"

mv "$project/profiles/Brewfile" "$fixture/unavailable-base"
if env -u DOTFILES_BREW_BASE "$project/.installer/install_mac.sh" > "$fixture/error" 2>&1; then
    echo 'Expected missing shared manifest to stop the checkout-local installer' >&2
    exit 1
fi
grep -F 'Base Brewfile is missing' "$fixture/error"
assert_equal "$calls" "$(cat "$BREW_CALLS")"

registry="$fixture/private registry"
mkdir -p "$registry/common" "$registry/project-only"
printf '# registry shared manifest\n' > "$registry/common/Brewfile"
printf '# registry profile manifest\n' > "$registry/project-only/Brewfile"
printf '%s\n' "$registry" > "$project/profiles/homebrew-registry"
env -u DOTFILES_BREW_BASE "$project/bin/dotfiles-profile" plan > "$fixture/plan"
grep -Fx "$(printf 'base_brewfile\t%s' "$registry/common/Brewfile")" "$fixture/plan"
grep -Fx "$(printf 'profile_brewfile\t%s' "$registry/project-only/Brewfile")" "$fixture/plan"
"$project/bin/dotfiles-profile" plan |
    grep -Fx "$(printf 'base_brewfile\t%s' "$DOTFILES_BREW_BASE")"
assert_equal "$calls" "$(cat "$BREW_CALLS")"

printf 'relative/path\n' > "$project/profiles/homebrew-registry"
if "$project/.installer/install_mac.sh" > "$fixture/error" 2>&1; then
    echo 'Expected invalid registry path to stop apply' >&2
    exit 1
fi
grep -F 'absolute path' "$fixture/error"
assert_equal "$calls" "$(cat "$BREW_CALLS")"

printf '%s\n' "$registry" > "$project/profiles/homebrew-registry"
printf 'fixture-cask second-cask\n' > "$registry/project-only/cask-skip"
HOMEBREW_BUNDLE_CASK_SKIP=local-cask "$project/.installer/install_mac.sh"
assert_equal $'project-only\tlocal-cask fixture-cask second-cask\nproject-only\tlocal-cask fixture-cask second-cask' \
    "$(tail -n 2 "$BREW_CALLS.skips")"
registry_status="$("$project/bin/dotfiles-profile" status)"

printf 'changed-cask\n' > "$registry/project-only/cask-skip"
env -u HOMEBREW_BUNDLE_CASK_SKIP "$project/.installer/install_mac.sh"
assert_equal $'project-only\tchanged-cask\nproject-only\tchanged-cask' "$(tail -n 2 "$BREW_CALLS.skips")"
changed_status="$("$project/bin/dotfiles-profile" status)"
[[ "$changed_status" != "$registry_status" ]]

calls="$(cat "$BREW_CALLS")"
printf 'invalid!\n' > "$registry/project-only/cask-skip"
if "$project/.installer/install_mac.sh" > "$fixture/error" 2>&1; then
    echo 'Expected invalid cask exclusions to stop apply' >&2
    exit 1
fi
grep -F 'cask-skip' "$fixture/error"
assert_equal "$calls" "$(cat "$BREW_CALLS")"
assert_equal "$changed_status" "$("$project/bin/dotfiles-profile" status)"

env -u HOMEBREW_BUNDLE_CASK_SKIP "$root/.installer/install_mac.sh"
assert_equal $'alpha\t\nalpha\t' "$(tail -n 2 "$BREW_CALLS.skips")"
