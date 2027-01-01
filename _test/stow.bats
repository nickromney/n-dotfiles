#!/usr/bin/env bats

setup() {
  export TEST_ROOT
  TEST_ROOT="$(mktemp -d)"
  export TEST_HOME="$TEST_ROOT/home"
  export TEST_REPO="$TEST_ROOT/repo"
  mkdir -p "$TEST_HOME" "$TEST_REPO/zsh"
  cp "$BATS_TEST_DIRNAME/../stow.sh" "$TEST_REPO/stow.sh"
  chmod +x "$TEST_REPO/stow.sh"
}

teardown() {
  rm -rf "$TEST_ROOT"
}

@test "stow is idempotent without unlinking correct links" {
  printf '%s\n' 'repository zsh config' > "$TEST_REPO/zsh/.zshrc"

  run env HOME="$TEST_HOME" "$TEST_REPO/stow.sh" zsh
  [ "$status" -eq 0 ]
  [ -L "$TEST_HOME/.zshrc" ]

  run env HOME="$TEST_HOME" "$TEST_REPO/stow.sh" zsh
  [ "$status" -eq 0 ]
  [[ "$output" != *"UNLINK:"* ]]
  [[ "$output" != *"LINK:"* ]]
}

@test "1Password agent config is stowed without folding its parent directories" {
  mkdir -p "$TEST_REPO/1password/.config/1Password/ssh"
  cp "$BATS_TEST_DIRNAME/../1password/.config/1Password/ssh/agent.toml" "$TEST_REPO/1password/.config/1Password/ssh/"
  run env HOME="$TEST_HOME" "$TEST_REPO/stow.sh" 1password
  [ "$status" -eq 0 ]
  [ -L "$TEST_HOME/.config/1Password/ssh/agent.toml" ]
  [ ! -L "$TEST_HOME/.config/1Password/ssh" ]
  [ ! -L "$TEST_HOME/.config/1Password" ]
  grep -Fq 'vault = "Work 2025 Client 2"' "$TEST_HOME/.config/1Password/ssh/agent.toml"
}

@test "a program installed into ~/.local/bin stays out of the repository" {
  mkdir -p "$TEST_REPO/git/.local/bin"
  touch "$TEST_REPO/git/.local/bin/op-ssh-sign"
  run env HOME="$TEST_HOME" "$TEST_REPO/stow.sh" git
  [ "$status" -eq 0 ]
  [ -L "$TEST_HOME/.local/bin/op-ssh-sign" ]
  [ ! -L "$TEST_HOME/.local/bin" ]
  [ ! -L "$TEST_HOME/.local" ]
  # Stow can still link the whole folder here: for macos-borders, or from an earlier run.
  cd "$BATS_TEST_DIRNAME/.."
  for package in git macos-borders; do
    for path in bin/slicer bin/openapi.yaml share/x; do
      git check-ignore -q --no-index "$package/.local/$path"
    done
  done
  run git check-ignore --no-index git/.local/bin/op-ssh-sign macos-borders/.local/bin/borders
  [ "$status" -eq 1 ]
}

@test "stow restow mode remains explicit" {
  printf '%s\n' 'repository zsh config' > "$TEST_REPO/zsh/.zshrc"
  env HOME="$TEST_HOME" "$TEST_REPO/stow.sh" zsh >/dev/null

  run env HOME="$TEST_HOME" "$TEST_REPO/stow.sh" --restow zsh

  [ "$status" -eq 0 ]
  [[ "$output" == *"UNLINK: .zshrc"* ]]
  [[ "$output" == *"LINK: .zshrc"* ]]
}

@test "stow list exposes macOS packages only on Darwin" {
  local mock_bin="$TEST_ROOT/bin"
  mkdir -p "$mock_bin"
  printf '%s\n' '#!/usr/bin/env bash' 'echo Darwin' >"$mock_bin/uname"
  chmod +x "$mock_bin/uname"

  run env PATH="$mock_bin:$PATH" "$TEST_REPO/stow.sh" --list

  [ "$status" -eq 0 ]
  [[ "$output" == *"aerospace"* ]]
  [[ "$output" == *"audio-priority-bar"* ]]
  [[ "$output" != *"omarchy"* ]]
}

@test "stow list excludes macOS packages on Linux" {
  local mock_bin="$TEST_ROOT/bin"
  mkdir -p "$mock_bin"
  printf '%s\n' '#!/usr/bin/env bash' 'echo Linux' >"$mock_bin/uname"
  chmod +x "$mock_bin/uname"

  run env PATH="$mock_bin:$PATH" "$TEST_REPO/stow.sh" --list

  [ "$status" -eq 0 ]
  [[ "$output" != *"aerospace"* ]]
  [[ "$output" != *"audio-priority-bar"* ]]
  [[ "$output" == *"omarchy"* ]]
}

@test "stow backup mode preserves an unmanaged dotfile before replacing it" {
  printf '%s\n' 'repository zsh config' > "$TEST_REPO/zsh/.zshrc"
  printf '%s\n' 'previous local zsh config' > "$TEST_HOME/.zshrc"
  local backup_dir="$TEST_ROOT/backups"

  run env HOME="$TEST_HOME" \
    /bin/bash "$TEST_REPO/stow.sh" --backup-conflicts --backup-dir "$backup_dir" zsh

  [ "$status" -eq 0 ]
  [ -L "$TEST_HOME/.zshrc" ]
  [ "$(cat "$TEST_HOME/.zshrc")" = "repository zsh config" ]
  [ "$(cat "$backup_dir/.zshrc")" = "previous local zsh config" ]
  [[ "$output" == *"Backed up .zshrc"* ]]
}

@test "stow backup mode uses the XDG state directory by default" {
  printf '%s\n' 'repository zsh config' > "$TEST_REPO/zsh/.zshrc"
  printf '%s\n' 'previous local zsh config' > "$TEST_HOME/.zshrc"
  local state_dir="$TEST_ROOT/state"

  run env HOME="$TEST_HOME" XDG_STATE_HOME="$state_dir" \
    "$TEST_REPO/stow.sh" --backup-conflicts zsh

  [ "$status" -eq 0 ]
  run find "$state_dir/n-dotfiles/stow-backups" -type f -name .zshrc -exec cat {} \;
  [ "$status" -eq 0 ]
  [ "$output" = "previous local zsh config" ]
}

@test "stow backup mode leaves package-local ignored files untouched" {
  mkdir -p "$TEST_REPO/codex/.codex/rules" "$TEST_HOME/.codex"
  printf '%s\n' 'config\.toml' > "$TEST_REPO/codex/.stow-local-ignore"
  printf '%s\n' 'repository placeholder' > "$TEST_REPO/codex/.codex/config.toml"
  printf '%s\n' 'repository rule' > "$TEST_REPO/codex/.codex/rules/default.rules"
  printf '%s\n' 'live machine config' > "$TEST_HOME/.codex/config.toml"
  local backup_dir="$TEST_ROOT/backups"

  run env HOME="$TEST_HOME" \
    "$TEST_REPO/stow.sh" --backup-conflicts --backup-dir "$backup_dir" codex

  [ "$status" -eq 0 ]
  [ "$(cat "$TEST_HOME/.codex/config.toml")" = "live machine config" ]
  [ ! -e "$backup_dir/.codex/config.toml" ]
  [ -L "$TEST_HOME/.codex/rules" ]
}

@test "stow rejects dry-run recovery without moving a conflict" {
  printf '%s\n' 'repository zsh config' > "$TEST_REPO/zsh/.zshrc"
  printf '%s\n' 'unmanaged zsh config' > "$TEST_HOME/.zshrc"

  run env HOME="$TEST_HOME" "$TEST_REPO/stow.sh" --dry-run --backup-conflicts zsh

  [ "$status" -eq 1 ]
  [ "$(cat "$TEST_HOME/.zshrc")" = "unmanaged zsh config" ]
  [[ "$output" == *"--dry-run and --backup-conflicts cannot be used together"* ]]
}

@test "stow rejects an option in place of the backup directory" {
  printf '%s\n' 'repository zsh config' > "$TEST_REPO/zsh/.zshrc"
  printf '%s\n' 'unmanaged zsh config' > "$TEST_HOME/.zshrc"

  run env HOME="$TEST_HOME" "$TEST_REPO/stow.sh" --backup-conflicts --backup-dir --restow zsh

  [ "$status" -eq 1 ]
  [[ "$output" == *"--backup-dir requires a path"* ]]
  [ "$(cat "$TEST_HOME/.zshrc")" = "unmanaged zsh config" ]
}

@test "stow detects all conflicts before changing any package" {
  mkdir -p "$TEST_REPO/aerospace/.config/aerospace"
  printf '%s\n' 'aerospace config' > "$TEST_REPO/aerospace/.config/aerospace/aerospace.toml"
  printf '%s\n' 'repository zsh config' > "$TEST_REPO/zsh/.zshrc"
  printf '%s\n' 'unmanaged zsh config' > "$TEST_HOME/.zshrc"

  run env HOME="$TEST_HOME" "$TEST_REPO/stow.sh" aerospace zsh

  [ "$status" -eq 1 ]
  [ ! -e "$TEST_HOME/.config" ]
  [ ! -L "$TEST_HOME/.config" ]
  [ "$(cat "$TEST_HOME/.zshrc")" = "unmanaged zsh config" ]
}

@test "stow restores staged backups when recovery preflight fails" {
  mkdir -p "$TEST_REPO/mise/.config/mise"
  printf '%s\n' 'repository zsh config' > "$TEST_REPO/zsh/.zshrc"
  printf '%s\n' 'repository mise config' > "$TEST_REPO/mise/.config/mise/config.toml"
  printf '%s\n' 'unmanaged zsh config' > "$TEST_HOME/.zshrc"
  printf '%s\n' 'blocks the .config directory' > "$TEST_HOME/.config"
  local backup_dir="$TEST_ROOT/backups"

  run env HOME="$TEST_HOME" \
    "$TEST_REPO/stow.sh" --backup-conflicts --backup-dir "$backup_dir" zsh mise

  [ "$status" -eq 1 ]
  [ ! -L "$TEST_HOME/.zshrc" ]
  [ "$(cat "$TEST_HOME/.zshrc")" = "unmanaged zsh config" ]
  [ ! -e "$backup_dir/.zshrc" ]
}

@test "stow removes the legacy n-borders integration after stowing macos-borders" {
  local mock_bin="$TEST_ROOT/bin"
  local launchctl_log="$TEST_ROOT/launchctl.log"
  mkdir -p \
    "$mock_bin" \
    "$TEST_REPO/macos-borders/.config/borders" \
    "$TEST_REPO/macos-borders/.local/bin" \
    "$TEST_HOME/.config/n-borders" \
    "$TEST_HOME/.local/bin" \
    "$TEST_HOME/.local/share/n-borders" \
    "$TEST_HOME/Library/LaunchAgents"
  printf '%s\n' '# config' > "$TEST_REPO/macos-borders/.config/borders/borders.conf"
  printf '%s\n' '#!/usr/bin/env bash' > "$TEST_REPO/macos-borders/.local/bin/borders"
  chmod +x "$TEST_REPO/macos-borders/.local/bin/borders"

  ln -s "$TEST_REPO/macos-borders/.config/n-borders/borders.conf" \
    "$TEST_HOME/.config/n-borders/borders.conf"
  ln -s "$TEST_REPO/macos-borders/.local/bin/n-borders" \
    "$TEST_HOME/.local/bin/n-borders"
  ln -s "$TEST_REPO/macos-borders/.local/share/n-borders/borders.swift" \
    "$TEST_HOME/.local/share/n-borders/borders.swift"
  printf '%s\n' 'old daemon' > "$TEST_HOME/.local/bin/n-borders-daemon"
  cat > "$TEST_HOME/Library/LaunchAgents/com.nickromney.n-borders.plist" <<'EOF'
<key>Label</key><string>com.nickromney.n-borders</string>
<string>$HOME/.local/bin/n-borders-daemon</string>
EOF
  cat > "$mock_bin/uname" <<'EOF'
#!/usr/bin/env bash
echo Darwin
EOF
  cat > "$mock_bin/launchctl" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" > "$launchctl_log"
EOF
  chmod +x "$mock_bin/uname" "$mock_bin/launchctl"

  run env \
    HOME="$TEST_HOME" \
    PATH="$mock_bin:$PATH" \
    STOW_LAUNCHCTL_CMD="$mock_bin/launchctl" \
    STOW_UID=501 \
    "$TEST_REPO/stow.sh" --dry-run macos-borders

  [ "$status" -eq 0 ]
  [ -L "$TEST_HOME/.config/n-borders/borders.conf" ]
  [ -f "$TEST_HOME/.local/bin/n-borders-daemon" ]
  [ -f "$TEST_HOME/Library/LaunchAgents/com.nickromney.n-borders.plist" ]
  [[ "$output" == *"Would remove $TEST_HOME/.local/bin/n-borders"* ]]
  [[ "$output" == *"Would unload gui/501/com.nickromney.n-borders"* ]]

  run env \
    HOME="$TEST_HOME" \
    PATH="$mock_bin:$PATH" \
    STOW_LAUNCHCTL_CMD="$mock_bin/launchctl" \
    STOW_UID=501 \
    "$TEST_REPO/stow.sh" macos-borders

  [ "$status" -eq 0 ]
  [ -L "$TEST_HOME/.config/borders" ]
  [ -f "$TEST_HOME/.config/borders/borders.conf" ]
  [ -L "$TEST_HOME/.local/bin/borders" ]
  [ ! -e "$TEST_HOME/.config/n-borders/borders.conf" ]
  [ ! -e "$TEST_HOME/.local/bin/n-borders" ]
  [ ! -e "$TEST_HOME/.local/share/n-borders/borders.swift" ]
  [ ! -e "$TEST_HOME/.local/bin/n-borders-daemon" ]
  [ ! -e "$TEST_HOME/Library/LaunchAgents/com.nickromney.n-borders.plist" ]
  [ "$(cat "$launchctl_log")" = "bootout gui/501/com.nickromney.n-borders" ]
}

@test "stow links .terraformrc and creates the shared plugin cache directory" {
  mkdir -p "$TEST_REPO/terraform"
  cp "$BATS_TEST_DIRNAME/../terraform/.terraformrc" "$TEST_REPO/terraform/.terraformrc"

  run env HOME="$TEST_HOME" "$TEST_REPO/stow.sh" --dry-run terraform
  [ "$status" -eq 0 ]
  [[ "$output" == *"Would create $TEST_HOME/.terraform.d/plugin-cache"* ]]
  [ ! -e "$TEST_HOME/.terraform.d/plugin-cache" ]

  run env HOME="$TEST_HOME" "$TEST_REPO/stow.sh" terraform
  [ "$status" -eq 0 ]
  [ -L "$TEST_HOME/.terraformrc" ]
  [ -d "$TEST_HOME/.terraform.d/plugin-cache" ]
  # shellcheck disable=SC2016 # the file must hold a literal $HOME, which Terraform expands
  grep -q '^plugin_cache_dir = "\$HOME/.terraform.d/plugin-cache"$' "$TEST_HOME/.terraformrc"

  touch "$TEST_HOME/.terraform.d/plugin-cache/keep"
  run env HOME="$TEST_HOME" "$TEST_REPO/stow.sh" terraform
  [ "$status" -eq 0 ]
  [ -f "$TEST_HOME/.terraform.d/plugin-cache/keep" ]
}
