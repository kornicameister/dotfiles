#!/usr/bin/env bash

profile_error() {
    printf 'dotfiles-profile: %s\n' "$*" >&2
    return 1
}

profile_hash() {
    shasum -a 256 | cut -d ' ' -f 1
}

workstation_fingerprint() {
    local uuid
    if [[ "$(uname -s)" != Darwin ]]; then
        profile_error 'Workstation fingerprints require macOS'
        return 1
    fi
    uuid="$(ioreg -rd1 -c IOPlatformExpertDevice | awk -F '"' '$2 == "IOPlatformUUID" {print toupper($4)}')" || return
    if [[ ! "$uuid" =~ ^[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}$ ]]; then
        profile_error 'Could not read IOPlatformUUID from ioreg'
        return 1
    fi
    printf '%s' "$uuid" | profile_hash
}

resolve_profile() {
    local root="$1" fingerprint line key name
    local config="${XDG_CONFIG_HOME:-$HOME/.config}/dotfiles"
    local mapping="${DOTFILES_PROFILE_MAP:-$config/profile-map.tsv}"
    local mapping_row=$'^([0-9a-f]{64})\t([a-z0-9][a-z0-9_-]*)$'
    selected_profile=
    fingerprint="$(workstation_fingerprint)" || return
    if [[ ! -f "$mapping" || ! -r "$mapping" ]]; then
        profile_error "Unregistered workstation. Create $mapping and register the output of dotfiles-profile fingerprint."
        return 1
    fi
    while IFS= read -r line || [[ -n "$line" ]]; do
        [[ -z "$line" || "$line" == '#'* ]] && continue
        if [[ ! "$line" =~ $mapping_row ]]; then
            profile_error "Invalid row in $mapping. Use a lowercase SHA-256, a tab, and a profile name."
            return 1
        fi
        key="${BASH_REMATCH[1]}"
        name="${BASH_REMATCH[2]}"
        [[ "$key" == "$fingerprint" ]] || continue
        if [[ -n "$selected_profile" ]]; then
            profile_error "Workstation has multiple registrations in $mapping."
            return 1
        fi
        selected_profile="$name"
    done < "$mapping"
    if [[ -z "$selected_profile" ]]; then
        profile_error "Unregistered workstation. Add the output of dotfiles-profile fingerprint to $mapping."
        return 1
    fi

    base_brewfile="${DOTFILES_BREW_BASE:-$root/Brewfile}"
    profile_brewfile="${DOTFILES_BREW_PROFILES:-$config/profiles}/$selected_profile/Brewfile"
    profile_state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles"
    if [[ ! -f "$base_brewfile" || ! -r "$base_brewfile" ]]; then
        profile_error "Base Brewfile is missing or unreadable at $base_brewfile. Restore it or set DOTFILES_BREW_BASE."
        return 1
    fi
    if [[ ! -f "$profile_brewfile" || ! -r "$profile_brewfile" ]]; then
        profile_error "Profile Brewfile is missing or unreadable at $profile_brewfile. Restore it or set DOTFILES_BREW_PROFILES."
        return 1
    fi
}

profile_selection() {
    printf 'profile\t%s\nbase_brewfile\t%s\nprofile_brewfile\t%s\n' "$selected_profile" "$base_brewfile" "$profile_brewfile"
}

profile_revision() {
    local base_revision profile_manifest_revision
    base_revision="$(profile_hash < "$base_brewfile")" || return
    profile_manifest_revision="$(profile_hash < "$profile_brewfile")" || return
    printf '%s\n%s\n%s\n' "$selected_profile" "$base_revision" "$profile_manifest_revision" | profile_hash
}

profile_status() {
    local last_profile=none last_revision=none
    profile_selection
    if [[ -f "$profile_state_dir/homebrew.tsv" ]]; then
        IFS=$'\t' read -r last_profile last_revision < "$profile_state_dir/homebrew.tsv" || return
    fi
    printf 'last_success_profile\t%s\nlast_success_revision\t%s\n' "$last_profile" "$last_revision"
}
