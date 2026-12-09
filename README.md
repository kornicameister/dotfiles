# dotfiles

macOS development environment configuration

## Content

- Neovim configuration (submodule)
- Fish shell configuration (submodule)
- Git configuration with delta integration
- Custom binaries and utilities
- Package management via [Homebrew profiles](#workstation-homebrew-profiles)
- Version managers:
  - asdf for Go, Java, Node, Ruby, and other runtimes
  - uv for Python versions and tools
- Development tools:
  - Docker (OrbStack)
  - Kubernetes (kind, helm)
  - AWS CLI and tools
  - Terraform
- Browsers:
  - Brave
  - Google Chrome
  - Arc
- AI tools:
  - Amazon Q
  - Cursor
  - Claude Code
- Python tools:
  - mypy (type checker)
  - flake8 (linter)
  - yapf (formatter)

## Installation

Run the [install](./install) script to set up the environment. The script handles:
- Installing packages via Homebrew
- Creating symlinks via dotbot
- Configuring version managers (asdf)
- Setting up Neovim
- Installing Python tools via uv

## Workstation Homebrew profiles

Every Mac selects one profile. The installer applies the local shared Brewfile first, then the selected profile Brewfile. Switching profiles adds the new selection and keeps packages already installed.

Keep the mapping and registry path in the Git-ignored local `profiles/` directory or outside the checkout. This example uses the synthetic profile name `example`. Run the following on each Mac, using its chosen profile name.

```bash
profile_config="$PWD/profiles"
profile=example
umask 077
mkdir -p "$profile_config"
fingerprint="$(./bin/dotfiles-profile fingerprint)" &&
  printf '%s\t%s\n' "$fingerprint" "$profile" >> "$profile_config/profile-map.tsv"

# Set the absolute path to your private Homebrew checkout.
( set -o noclobber; printf '%s\n' /path/to/private/homebrew > "$profile_config/homebrew-registry" )
./bin/dotfiles-profile plan
./bin/dotfiles-profile status
./bin/dotfiles-profile exec -- sh -c 'printf "%s\n" "$DOTFILES_PROFILE"'
```

The mapping uses one lowercase SHA-256 fingerprint and profile name per line, separated by a tab. Edit an existing row when reassigning a Mac. The map, machine fingerprints and profile package selections belong in local files or a private repository.

A checkout with `profiles/profile-map.tsv` uses that local directory. Otherwise, the installer looks in `${XDG_CONFIG_HOME:-$HOME/.config}/dotfiles`. Put the absolute path to the private registry checkout in `homebrew-registry` next to the map. The installer loads `common/Brewfile` and `<profile>/Brewfile` directly from that checkout.

To skip casks for a single profile, put their names on one space-separated line in `<profile>/cask-skip`, next to that profile's Brewfile. The installer skips those casks in both Brewfiles and keeps any existing `HOMEBREW_BUNDLE_CASK_SKIP` exclusions.

Existing installations without `homebrew-registry` can still read a shared Brewfile next to the map and a per-profile Brewfile under the local profiles directory. The environment overrides below apply to either layout.

| Variable | Override |
| --- | --- |
| `DOTFILES_PROFILE_MAP` | Path to the mapping file |
| `DOTFILES_BREW_BASE` | Path to the shared Brewfile |
| `DOTFILES_BREW_PROFILES` | Directory containing `<profile>/Brewfile` for each profile |

Run `./install --dry-run` to preview the full installer, or `./bin/dotfiles-profile plan` to inspect the Homebrew selection without preparing Dotbot. To apply only Homebrew, run `./.installer/install_mac.sh`. Status reports the selected profile and the last successful profile and revision. The revision is derived from the profile name and both manifest contents. A failed apply preserves the previous record in `${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles/homebrew.tsv`. Correct the error and rerun the same command.

## Kornik preview

[Kornik](https://github.com/kornicameister/kornik) reads [kornik.toml](./kornik.toml) from this checkout. The manifest describes Homebrew, config links, Fish, Neovim, Git, and AI tooling as separate components.

```bash
kornik --repo "$PWD" profile
kornik --repo "$PWD" plan
kornik --repo "$PWD" sync --component homebrew
kornik --repo "$PWD" apply --component files
kornik --repo "$PWD" apply --component fish
kornik --repo "$PWD" apply --component neovim
```

Each component can declare its source directly. This checkout uses `file://.` for shared files and Git URIs for Fish and Neovim. Update the dotfiles checkout itself with Git.

For Fish and Neovim, [kornik.lock.toml](./kornik.lock.toml) pins the source checkouts. `plan` shows their locations and reports link conflicts. `apply` checks out the pins. To update a source, run `sync --component fish` followed by `upgrade --component fish`, or use `neovim` for both commands. Sync fetches a candidate. Upgrade verifies it, requires a fast-forward from the current pin, and records the new SHA. Neovim restores plugins from the pinned source’s `lazy-lock.json`.

`sync --component homebrew` fast-forwards the configured registry when the checkout is clean. Use `upgrade --component homebrew` to apply package updates from the current registry checkout. Kornik preflights links and reports an existing destination that is owned by another checkout or is a regular file. The legacy `./install` entry point remains available while the two installers are checked on fresh and existing systems.

## Structure

```
.
├── aws/                    # Amazon Q configuration
├── bin/                    # Custom scripts
├── config/
│   ├── fish/              # Fish shell (submodule)
│   ├── nvim/              # Neovim (submodule)
│   ├── mypy/              # Python type checker config
│   ├── yapf/              # Python formatter config
│   └── flake8             # Python linter config
├── git_template/          # Git hooks
├── ssh/                   # SSH configuration
├── profiles/              # Local Git-ignored profile mapping and registry path
├── gitconfig              # Git configuration
├── gitignore              # Global gitignore
└── install                # Installation script
```

## CI

Dotfiles are validated via GitHub Actions to ensure clean deployment on fresh systems.

## Credits

- [SSH Compression](https://www.gidblog.com/enable-compression-for-ssh/)

## Skills

Personal skills are maintained in the private [kornicameister/skills](https://github.com/kornicameister/skills) repository. It contains 11 personal packages, the pinned `find-docs` and `mastering-typescript` upstream snapshots, and platform-specific Graphify bundles. `registry.json` records their sources, versions and local additions. Official AWS skill packages are excluded; AWS MCP configuration and plugins remain separaate.

Dotfiles tracks `skills.lock.json`, which pins the private repository commit and the `tsx` runner. The TypeScript installer, its tests and type-checking tools belong to the private repository. The bootstrap uses `npx tsx` directly and needs no new `package.json`, npm lock or intalled dependencies in dotfiles.

```bash
./install                     # Full bootstrap, including skills
./install --skills-only       # Skills with existing Git/SSH access
./install --skills-only --dry-run
```

Skills-only mode requires Git, Node.js, npm/npx and uv. It does not run Homebrew, Git profile setup or Neovim configuration. Dotbot always runs from its pinned submodule. On a fresh checkout, initialize that submodule before a dry run:

```bash
git submodule update --init --recursive -- dotbot
```

The private checkout lives at `~/.local/share/kornicameister/skills`. Installation checks out the exact commit from the lock, stages packages through pinned `skills --copy` in a temporary home with telemetry disabled, then verifies conflicts before activation.

The bootstrap exposes the same checkout at `~/dev/my-skills` through an absolute symlink. Both paths share files, the Git branch, index and commts. Existing symlinks to this checkout are preserved, including relative links. A file, directory or symlink to another target at the development path stops installation without overwriting it. The alias is created only after the pinned checkout is ready. Both dry-run modes describe this step without changing HOME or fetching the repository.

Edit skills through either path. A dirty checkout blocks installation; a clean chckout can be switched to the commit in `skills.lock.json`. Commit local work before installing. To remove only the development alias, run `unlink ~/dev/my-skills`; the checkout and its files remain in place.

### Linked folders and local test skills

| Platform | Discovered directory | Backing directory in dotfiles |
| --- | --- | --- |
| Claude Code | `~/.claude/skills` | `claude/skills` |
| Codex | `~/.codex/skills` | `codex/skills` |

Both platfrom directories remain symlinks. Their installed packages are independent copies. During migration, managed Codex copies move from `~/.agents/skills`; unrelated skills there are preserved.

Each backing directory tracks a `.gitignore` with this default:

```gitignore
*
!.gitignore
```

Add a local test skill beside the installed ones, for example `codex/skills/local-demo/SKILL.md`. It is available locally without adding it to `kornicameister/skills` or tracking it in dotfiles. To version it temporarily, add exceptions to `codex/skills/.gitignore`:

```gitignore
!local-demo/
!local-demo/**
```

Use the equivalent Claude directory when testing there. The installer preserves unknown packages and `.gitignore` exceptions. A managed package with local edits, or an unknown package using a managed name, stops installation. Keep platform-managed `.system` and `synced`, caches, bytecode and backups out of the index.

### Changes, recovery and verification

Before editing skills or usiing a skill that will modify files, commit the existing affected files locally. Use `conventional-commits`; a backup does not replace this commit. Pushing is a separate decision and is not required for local work. A fresh machine can fetch a pinned private commit only after that commit has been pushed.

Installation errors stop the bootstrap. Backups and transaction journals live in `~/.local/state/kornicameister/skills/backup-*`. A completed installation prints its rollback command. Rollback refuses to overwrite later changes. Inspect the journal before recovering an interrupted installation; never remove a lock while its installer is running.

Bootstrap tests use local Git repositories, temporary homes and fixtures for package managers and application setup:

```bash
uvx --python 3.13 --with pytest-mock==3.17.0 --with faker==40.43.0 pytest@9.2.0 tests -q
```

The private repository owns installer tests and `./typecheck`. Its tests cover independent copies, conflicts, download failures, repeated installs, symlinks, preserved local files and rollback. Behavior scenarios are documented separately; instruction-preservation checks do not prove live agent behavior. The `update-skills` skill will be added after migration acceptance.

Keep client names, repository paths and project context out of shared `claude/settings.json`, especially `autoMode.environment`. Project-specific settings belong in an ignored project-local `.claude/settings.local.json`; never persist them in global dotfiles.

Shared `claude/settings.json` and `codex/config.toml` are clean templates, copied only when local settings are absent or still linked to those templates. Existing local files are preserved. Application writes, project trust and hook state remain outside Git. `~/.claude.json` is application-owned state and must never be linked into or tracked by dotfiles. Keep project-specific context out of shared templates.
