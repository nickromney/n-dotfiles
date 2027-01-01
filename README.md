# n-dotfiles

An opinionated dotfiles setup designed to:

- work on Mac OS X with brew
- work on Ubuntu (particularly in dev containers)
- be simple enough to reason about at a glance

## Design considerations

- I work on Mac OS X
- I'm a DevOps Engineer by recent training, so like idempotent code
- The setup is three declarative layers, each owned by a tool someone
  else maintains:

| Layer | Owns | Source of truth |
|-------|------|-----------------|
| `brew bundle` | Casks, fonts, Mac App Store apps, mac-only formulae | [Brewfile](Brewfile) ([Brewfile.posix](Brewfile.posix) on Linux) |
| `mise install` | Cross-platform CLI tools and language runtimes | [mise/.config/mise/config.toml](mise/.config/mise/config.toml) |
| `stow` | Dotfile symlinks into `$HOME` | The stow trees (`zsh/`, `git/`, `nvim/`, ...) via [stow.sh](stow.sh) |

I looked at [nix flakes](https://nixos.wiki/wiki/flakes) but although I'm often tweaking my configuration, I don't need to set up whole new machines enough to warrant it. This [blog](https://jvns.ca/blog/2023/11/11/notes-on-nix-flakes/) from Julia Evans convinced me away from it.

AI CLIs (claude, codex, opencode, copilot) are deliberately unmanaged:
they self-update via their own native installers, and pinning them
through a package manager just fights the updater. Install them with
their official one-liners and let them look after themselves.

[Slicer](https://slicervm.com) and superterm are unmanaged for a different
reason: they're a paid tier, licensed together (currently billed through a
GitHub-linked subscription), not free packages a package manager should
track. Install and license them directly rather than through
Brewfile/mise — the shell configs (`zsh/.zshrc`, `bash/.bashrc`) already
guard their hooks with `command -v superterm`, so nothing breaks on a
machine without an active license.

## Quick Start

### Fresh macOS Installation

For a brand new Mac, use the bootstrap script:

```bash
# Create directory structure and clone
mkdir -p ~/Developer/personal
cd ~/Developer/personal
git clone https://github.com/nickromney/n-dotfiles.git
cd n-dotfiles

# Preview, then run: Homebrew + Brewfile + stow + optional Borders + mise
./bootstrap.sh --dry-run --no-input --skip-1password
./bootstrap.sh

# Apply macOS settings (dock, defaults)
make configure
```

Or run the whole personal flow (bootstrap + macOS settings + SSH from
1Password) in one script:

```bash
./setup-personal-mac.sh --dry-run
./setup-personal-mac.sh
```

### Existing System

```bash
make install    # host-appropriate package layer + stow + mise (idempotent)
make update-all # update managed tools and repository dependencies
```

If an older unmanaged dotfile conflicts with a tracked Stow package,
`make install` moves the old file under
`${XDG_STATE_HOME:-~/.local/state}/n-dotfiles/stow-backups/` before linking the
repository version. The backup path is printed during installation.

### Stow-only machine (e.g. work)

The work machine gets dotfiles only — no package management:

```bash
git clone https://github.com/nickromney/n-dotfiles.git
cd n-dotfiles
./stow.sh --dry-run   # preview (shows conflicts with existing files)
./stow.sh             # symlink everything
./stow.sh zsh git     # or just selected packages
```

`./stow.sh --adopt` pulls pre-existing real files into the repo if you
want to keep them — review with `git diff` afterwards.
`./stow.sh --backup-conflicts` instead preserves those files in a separate
backup and keeps the repository version authoritative. Plain `./stow.sh` and
`make stow` remain conservative and fail before changing anything when a
conflict exists.

### Linux

For a general Linux host where the prerequisites are already installed:

```bash
make linux-install                  # symlink dotfiles + install mise tools
```

`Brewfile.posix` remains available for Linux hosts that intentionally use
Homebrew, but it is not part of the Arch/Omarchy path.

For Omarchy/Arch, keep Omarchy's system packages and Super-key defaults, then
layer selected Stow packages and the separate Caps-Lock Hyper bindings on top.
There's no Brewfile on this path — `./bootstrap-omarchy.sh --dry-run`
mechanizes the pacman + stow + Zsh login shell + keyd + mise sequence; see
[omarchy/README.md](omarchy/README.md) for the full walkthrough and the parts
that stay manual (1Password sign-in, git SSH signing, mail client choice).

## Using the Makefile

```bash
make install       # host-appropriate package layer + stow + mise
make linux-install  # Linux: stow + mise, no Homebrew
make omarchy-setup  # Arch/Omarchy: pacman prerequisites + personal layers
make stow          # symlink dotfiles only
make update-all    # update managed tools and dependencies with the normal cooldown
make configure     # apply macOS settings (MACOS_PROFILE=personal|work)
make lint          # shellcheck + markdownlint-cli2
make test          # full BATS suite
make audit         # package drift plus deep Homebrew/mise/PATH/app audit
```

> **Note:** Mac App Store installs require you to sign in via the App
> Store app and click "Get" once per app before `brew bundle` can
> install them via `mas`.

## Tool Management

### Adding a CLI tool

Add one line to [mise/.config/mise/config.toml](mise/.config/mise/config.toml):

```toml
[tools]
kubectl = "1.38.0"                         # short name from `mise registry`
"github:cilium/hubble" = "1.20.5"          # or any GitHub release directly
```

Then run `mise install`. The same entry works on macOS and Linux.
Useful commands:

```bash
mise registry <name>   # check whether a tool has a short name
mise ls                # what is installed/active
mise outdated --bump   # check for releases beyond the exact pins
mise use <name>@<reviewed-version> # explicitly change a repository pin
mise use -g go@<reviewed-version>  # the same, for the global config
```

To update all managed components, use the repeatable maintenance entrypoint:

```bash
make update-all-preview
make update-all
```

For today's latest releases, including major versions, bypass the cooldown for
one invocation:

```bash
make update-all-preview NO_COOLDOWN=1
make update-all NO_COOLDOWN=1 NO_INPUT=1
```

The entrypoint updates Homebrew formulae and eligible casks, mise pins, the repository's
Bun and uv dependencies, Mac App Store apps, and Rust toolchains. Use
`make update-mise NO_COOLDOWN=1 NO_INPUT=1` to run one component.
The other component targets are `update-brew`, `update-dependencies`,
`update-mas`, and `update-rust`. Add `DRY_RUN=1` to preview any component.
For example, retry a Homebrew update that needs a sudo password with
`make update-brew NO_COOLDOWN=1` in your terminal. It retains old mise versions and skips Homebrew cleanup. A failed
step produces a nonzero exit status, while independent components still run.
Self-updating casks retain their native updaters and release channels. The
entrypoint does not use Homebrew's `--greedy` option: Homebrew receipts can lag
behind an app's actual version, so a forced replacement can downgrade the app
or switch it from beta/nightly to stable.
The mise step checks again for eligible upgrades after installation. The
dependency step audits both lockfiles and rebuilds the compiled `browser-tools`
with the new Bun runtime, then checks its help command. If uv cannot restore
the normal cooldown metadata without changing the updated dependency set, the
step retains the emergency lockfile and reports a failure for review.

Mise, Bun, and uv use the seven-day cooldown unless `--no-cooldown` is present.
Homebrew, App Store, and Rust use their native update policies. Homebrew
previews use cached metadata; refresh it first with
`./scripts/brew-with-policy.sh update` when needed. AI CLI native installers,
OS updates, running processes, containers, and binaries built in other projects
need their own updates or restarts. Updating Go does not rebuild existing Go
programs. A completed update is not a certificate-revocation audit.

Normal updates keep a seven-day release cooldown. Preview and apply mise pin
updates with:

```bash
make mise-bump-preview
make mise-bump
```

For an urgent security fix, including a compromised CA intermediate, override
that cooldown for one invocation. Limit the update to the affected tools when
possible, and review the upstream advisory and release before applying:

```bash
make mise-bump-preview MISE_MINIMUM_RELEASE_AGE=0d MISE_BUMP_TOOLS="node bun"
make mise-bump MISE_MINIMUM_RELEASE_AGE=0d MISE_BUMP_TOOLS="node bun"
```

These commands can cross major versions. `MISE_BUMP_TOOLS` accepts mise tool
names or version requests. Exact version requests bypass mise's age filter,
so check publication dates when selecting explicit versions during normal
maintenance. `mise outdated --bump` reports all newer releases regardless of
whether they have passed the cooldown.

Bun and uv also retain their seven-day defaults. Their emergency overrides
apply only to the command that receives them:

```bash
(cd scripts && bun update --minimum-release-age 0 --dry-run)
(cd scripts && bun update --minimum-release-age 0)
uv lock --upgrade --exclude-newer "0 days"
```

Scope Bun updates by adding package names, or uv updates with
`--upgrade-package <package>` instead of `--upgrade`. Review and retain the
resulting lockfile changes, without editing the default cooldown settings.
Never bypass TLS certificate verification to fetch a security update. If a CA
is compromised, use the advisory's trusted recovery route and update the
relevant trust store or runtime. Reducing release age does not revoke a CA.

Use `mise install` to apply the repository's existing pins.

### Adding a mac app, font, or formula

Add a `cask`/`brew`/`mas` line to the [Brewfile](Brewfile) and run
`make install` (or `brew bundle --file Brewfile`).

AudioPriorityBar owns its own build, installation, release, and notarisation
workflow in the sibling
[`~/Developer/personal/AudioPriorityBar`](../AudioPriorityBar) checkout. Use
that repository's `make dev`, `make install`, or release workflow. This repo
only stows the stable preference configuration and provides
`scripts/configure-audio-priority-bar.sh` for applying it.

Borders likewise owns its app source, build, and release workflow in the
optional sibling [`~/Developer/personal/borders`](../borders) checkout. The
macOS bootstrap and `make install` flows automatically run its `make install`
when that checkout is present, and skip it when it is absent. This repo only
stows the stable configuration and the `borders` command wrapper.

The `audio-priority-bar` Stow package links the stable priority configuration
to `~/.config/audio-priority-bar/preferences.plist`. The installer merges
those keys into the app's `com.example.AudioPriorityBar` UserDefaults domain
on every run while preserving its timestamped `knownDevices` cache.

To find drift in either direction, run `make audit` — it reports package drift
and a deeper Homebrew/mise/PATH/application inventory. It reports
Brewfile entries missing from the machine and installed packages
missing from the Brewfile.

## Harness Assets

Private harness assets are reconciled from the optional sibling
`../harnesses-private` repo into the Claude skill root. The selected Josh
Pigford, Matt Pocock, JSM, pstack, and Cloudflare skills from `load/global.txt` are also exposed through the shared
global and Codex views; other private providers remain Claude-only. Only
skills selected by provider load manifests are exposed. When two loaded
providers use the same skill directory name, each uses a deterministic
`<provider>-<skill>` destination name.
Run this from the `n-dotfiles` repo root:

```bash
./scripts/sync-private-harness-assets.sh --dry-run
./scripts/sync-private-harness-assets.sh --execute
```

Use `--private-root <path>` if the private harness repo is not a sibling of
`n-dotfiles`.

## macOS System Configuration

Light-touch macOS configuration management:

```bash
# Show current system settings
./_macos/macos.sh

# Apply personal configuration
./_macos/macos.sh personal.yaml

# Dry run to preview changes
./_macos/macos.sh -d personal.yaml

# Non-interactive apply with follow-up instructions instead of prompts
./_macos/macos.sh --no-input personal.yaml

# Equivalent Makefile helper
make configure
```

See [_macos/README.md](_macos/README.md) for detailed macOS configuration options.

## 1Password Integration

This repository includes comprehensive 1Password integration for secure credential and configuration management.

### SSH Configuration Management

The `setup-ssh-from-1password.sh` script manages SSH configuration with security by default:

#### Default (Safe) Mode

```bash
# Download base SSH config + per-profile fragment + public keys only
./setup-ssh-from-1password.sh --profile personal --no-input

# Check what's available without downloading
./setup-ssh-from-1password.sh --profile personal --dry-run --no-input
```

In safe mode:

- Downloads base SSH config from 1Password (stored as Secure Note)
- Downloads a per-profile SSH config fragment from 1Password
- Downloads **public keys only** for reference
- Private keys remain in 1Password
- Uses 1Password SSH Agent for authentication

#### Unsafe Mode (When 1Password SSH Agent Isn't Available)

```bash
# Download private keys (requires explicit confirmation)
./setup-ssh-from-1password.sh --profile personal --unsafe

# Non-interactive private-key download
./setup-ssh-from-1password.sh --profile personal --unsafe --yes --no-input
```

Use unsafe mode when:

- 1Password SSH Agent cannot be installed in your environment
- You're using a restricted system without agent support
- You need keys for backup/migration purposes

### Git Configuration Management

The `setup-gitconfig-from-1password.sh` script manages work-specific Git configurations:

```bash
# Download work Git config from 1Password
./setup-gitconfig-from-1password.sh

# Check availability without downloading
./setup-gitconfig-from-1password.sh --dry-run
```

This allows you to:

- Store work-specific Git config in 1Password
- Automatically apply it to `~/Developer/work/.gitconfig_include`
- Keep work email and GitHub Enterprise settings secure
- Use `includeIf` in main `.gitconfig` for automatic switching

### AWS Credentials Helper

The `aws/.aws/aws-1password` script provides on-demand AWS credential fetching:

```bash
# Configure AWS CLI to use 1Password
aws configure set credential_process "$HOME/.aws/aws-1password --username default"

# For different profiles
aws configure set credential_process "$HOME/.aws/aws-1password --username tfcli" --profile terraform
```

This approach:

- The helper does not write fetched credentials to disk. AWS CLI role and login flows can cache credentials locally; keep `~/.aws` machine-local. See [AWS credential caching](https://docs.aws.amazon.com/cli/latest/userguide/cli-configure-files.html).
- Fetches credentials from 1Password when needed
- Works seamlessly with AWS CLI and SDKs
- Supports multiple AWS accounts/profiles

### Setting Up 1Password Items

#### SSH Keys

1. Open 1Password and create new item → SSH Key
2. Name it exactly as expected by the script:
   - `personal_github_authentication`
   - `personal_github_signing`
   - `work_2024_client_1_aws`
   - `work_2025_client_1_github`
   - `work_2025_client_2_github`
   - `work_2025_client_2_gitea`
   - `work_2025_client_2_ado`
3. Paste your private key
4. Save to the vault expected by the script for that key

#### SSH Config

1. Create new item → Secure Note
2. Name it: `~/.ssh/config`
3. Add your base SSH configuration, for example:

   ```sshconfig
   Host *
     IdentityAgent "~/.1password/agent.sock"

   Include ~/.ssh/config.d/*.conf
   Include ~/.ssh/config.d/*/*.conf
   ```

4. Save it in the vault selected by `SSH_CONFIG_VAULT` or `VAULT`

#### SSH Config Fragments

1. Create new item → Secure Note
2. Name it as one of:
   - `~/.ssh/config.d/personal.conf`
   - `~/.ssh/config.d/work-2024-client-1.conf`
   - `~/.ssh/config.d/work-2025-client-1.conf`
   - `~/.ssh/config.d/work-2025-client-2.conf`
3. Add only the host stanzas for that profile
4. Save it in the same vault as that profile's SSH keys

#### Git Config

1. Create new item → Secure Note
2. Name it: `work .gitconfig_include`
3. Add your work-specific Git configuration:

   ```ini
   [url "github-work:OrgName/"]
     insteadOf = git@github.com:OrgName/
     insteadOf = https://github.com/OrgName/

   [url "git@ado-work-2025-client-2:v3/ORG/PROJECT/"]
     insteadOf = git@ssh.dev.azure.com:v3/ORG/PROJECT/

   [user]
     email = work@company.com
   ```

4. Save to "Private" vault

#### AWS Credentials

1. Create new item → API Credential (or custom item)
2. Name it `AWSCredsUsername<login>`, where `<login>` is your macOS user name or `AWS_1PASSWORD_USER`; see [aws/.aws/README.md](aws/.aws/README.md)
3. Add fields:
   - `ACCESS_KEY`: Your AWS Access Key ID
   - `SECRET_KEY`: Your AWS Secret Access Key
4. Save to "CLI" vault (or adjust in script)

### Security Benefits

- **Secret sources**: Credentials are fetched from 1Password. Unsafe SSH mode exports private keys and creates local backups; keep those files out of Git.
- **Encryption boundary**: 1Password protects its stored items. Downloaded keys, configs, and backups rely on host disk encryption and file permissions.
- **Audit visibility**: This repo does not implement a credential access log. [1Password usage reports](https://support.1password.com/reports/) depend on the account plan, permissions, and supported clients.
- **Easy rotation**: Update credentials in one place
- **Team sharing**: Safely share vaults with team members
- **MFA protection**: Enable [1Password two-factor authentication](https://support.1password.com/two-factor-authentication/) for account sign-in. It does not require a new second factor for every CLI credential read.

## Package Manager Setup

### Installing Rust/Cargo

The dotfiles manage PATH configuration for Rust/Cargo in `zsh/.zshrc`. To prevent rustup from modifying your shell files during installation:

```bash
# Install Rust without modifying shell configuration
curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- --no-modify-path
```

The `--no-modify-path` flag prevents rustup from adding its own PATH configuration to your shell files, since the dotfiles already handle `$HOME/.cargo/bin` in the managed PATH configuration.

Alternatively, you can:

- Set `RUSTUP_MODIFY_PATH=false` before running the installer
- Choose "Customize installation" (option 2) and decline PATH modification

### PATH Management

The ZSH configuration automatically adds tool directories to PATH if they exist:

- `$HOME/.local/bin` - Local user binaries
- `$HOME/.cargo/bin` - Rust/Cargo binaries
- `$HOME/.local/share/mise/shims` - mise-managed tools (non-interactive shells)
- `$HOME/Library/Application Support/com.silo.desktop/bin` - Silo CLI (macOS)
- `$HOME/.lmstudio/bin` - LM Studio CLI

Each directory is only added if it exists, preventing errors on partial installations. Interactive zsh shells also run `mise activate`, which keeps tool versions in sync per directory.

## Shell Configuration

The ZSH configuration (in `zsh/.zshrc`) uses **defensive programming** - every tool is checked before use, ensuring it works across all environments (personal Mac, work Mac, fresh installs, dev containers).

### FZF + Bat File Preview Helpers

Quick file finding with syntax-highlighted previews:

```bash
f          # Launch fzf fuzzy finder
bf         # Select file, open in bat pager
nf         # Select file, open in neovim
pf         # Select file, copy path to clipboard
```

All commands show bat-powered syntax highlighting with line numbers in the preview pane.

### Conditional Features

The shell adapts based on installed tools:

- **Completions**: kubectl, gh, and other CLI tools. The `k` alias and its completion load from this
  checkout; set `DOTFILES_DIR` if it is not at `~/Developer/personal/n-dotfiles`
- **Integrations**: direnv, zoxide, starship, mise
- **Plugins**: zsh-autosuggestions, zsh-syntax-highlighting (via Homebrew)
- **Aliases**: Conditional git, navigation, and file listing shortcuts

See [zsh/README.md](zsh/README.md) for complete shell configuration documentation.

## Directory Structure

```shell
.
├── Brewfile         # macOS layer: casks, fonts, mas apps, formulae
├── Brewfile.posix   # Linux (Homebrew on Linux) formulae
├── bootstrap.sh     # Fresh-Mac bootstrap: brew + Brewfile + stow + mise
├── stow.sh          # Stow entrypoint (all a work machine needs)
├── Makefile         # install / stow / update / configure / test targets
├── mise/            # Stow tree for ~/.config/mise/config.toml (CLI tools)
├── _macos/          # macOS system configuration
│   ├── macos.sh     # macOS settings script
│   └── *.yaml       # Settings profiles (personal, work)
├── _test/           # BATS suites, shellcheck, Lima smoke tests
└── */               # Stow directories for dotfiles
    ├── aerospace/   # Tiling window manager
    ├── git/         # Git configuration
    ├── nvim/        # Neovim config
    ├── tmux/        # Tmux config
    ├── zsh/         # Zsh configuration
    └── ...          # Other tool configs
```

## Testing

The repository includes a test suite using BATS (Bash Automated Testing System):

```bash
# Install BATS (required for testing)
mise install                # cross-platform: bats is in mise/.config/mise/config.toml
brew install bats-core      # macOS/Homebrew-on-Linux, alternative
sudo pacman -S bats         # Arch/Omarchy, alternative
sudo apt-get install bats   # Ubuntu/Debian, alternative

# Run all tests (the pre-push gate runs: uv run --locked make test)
./_test/run_tests.sh

# Run a single suite
bats _test/makefile.bats
```

### Local Git hooks

Local validation runs through lefthook.

```bash
# Install hooks
lefthook install
# or
make hooks

# Skip a hook for an intentional one-off
LEFTHOOK=0 git commit -m "message"
git push --no-verify

# Run the pre-push gate manually
lefthook run pre-push --force
```

### Ubuntu 24.04 Lima smoke test (non-mac/POSIX path)

A Lima-based Ubuntu 24.04 smoke test validates the Linux path:
Homebrew on Linux + `Brewfile.posix`, `stow.sh` in a fresh `$HOME`,
and the global mise config.

```bash
# Start/create test VM
make test-lima-up

# Run POSIX/non-mac smoke tests in the VM
make test-lima-run

# One-shot: start VM (if needed) + run smoke tests
make test-lima

# Optional lifecycle helpers
make test-lima-status
make test-lima-down
make test-lima-destroy

# Optional: make shellcheck failures blocking for this VM run
STRICT_SHELLCHECK=true make test-lima-run
```

See [_test/README.md](_test/README.md) for suite structure and the
mocking framework.

## Inspiration

- [idcrook](https://github.com/idcrook/i-dotfiles) - elegant usage of GNU stow
- [Typecraft Dev](https://github.com/typecraft-dev/dotfiles) - because of the excellent YouTube video walkthroughs - "be a better nerd"
- [Omer Hamerman / DevOpsToolbox](https://github.com/omerxx/dotfiles) - again, a fan of the YouTube video walkthroughs
- [Christian Sutter](https://github.com/csutter/punkt) - I used to work with Christian, and learned lots from pair programming with him.
- [Rob / Tech Craft](https://www.youtube.com/@tech_craft/videos) - Not posted for a while, but excellent videos
