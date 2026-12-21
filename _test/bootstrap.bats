#!/usr/bin/env bats

load helpers/mocks.bash

setup() {
  setup_mocks

  export REPO_ROOT
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  export BOOTSTRAP_SCRIPT="$REPO_ROOT/bootstrap.sh"
  export TEST_HOME
  TEST_HOME="$(mktemp -d)"
}

teardown() {
  teardown_mocks
  rm -rf "$TEST_HOME"
}

@test "bootstrap: help output includes examples" {
  run "$BOOTSTRAP_SCRIPT" --help

  [ "$status" -eq 0 ]
  [[ "$output" == *"Usage:"* ]]
  [[ "$output" == *"Examples:"* ]]
  [[ "$output" == *"--no-input"* ]]
}

@test "bootstrap: dry-run works non-interactively" {
  run env \
    HOME="$TEST_HOME" \
    OSTYPE="darwin22" \
    PATH="$MOCK_BIN_DIR:/usr/bin:/bin" \
    "$BOOTSTRAP_SCRIPT" --dry-run --no-input --skip-1password --skip-brewfile --skip-stow --skip-mise

  [ "$status" -eq 0 ]
  [[ "$output" == *"Running in dry-run mode"* ]]
  [[ "$output" == *"[dry-run] Would execute: mkdir -p"* ]]
  [[ "$output" == *"Skipping 1Password installation"* ]]
  [[ "$output" != *"Do you use 1Password"* ]]
}

@test "bootstrap: explicit 1Password install is previewed in dry-run mode" {
  run env \
    HOME="$TEST_HOME" \
    OSTYPE="darwin22" \
    PATH="$MOCK_BIN_DIR:/usr/bin:/bin" \
    "$BOOTSTRAP_SCRIPT" --dry-run --install-1password --skip-brewfile --skip-stow --skip-mise

  [ "$status" -eq 0 ]
  [[ "$output" == *"brew install --cask 1password"* ]]
  [[ "$output" == *"brew install --cask 1password-cli"* ]]
}

@test "bootstrap: dry-run previews installation of a local Borders checkout" {
  local borders_repo="$TEST_HOME/Developer/personal/borders"
  mkdir -p "$borders_repo"
  touch "$borders_repo/Makefile"

  run env \
    HOME="$TEST_HOME" \
    OSTYPE="darwin22" \
    PATH="$MOCK_BIN_DIR:/usr/bin:/bin" \
    "$BOOTSTRAP_SCRIPT" --dry-run --no-input --skip-1password --skip-brewfile --skip-stow --skip-mise

  [ "$status" -eq 0 ]
  [[ "$output" == *"Would execute: make -C $borders_repo install"* ]]
}

@test "bootstrap: conflicting 1Password flags fail fast" {
  run env \
    HOME="$TEST_HOME" \
    OSTYPE="darwin22" \
    PATH="$MOCK_BIN_DIR:/usr/bin:/bin" \
    "$BOOTSTRAP_SCRIPT" --install-1password --skip-1password

  [ "$status" -eq 1 ]
  [[ "$output" == *"--install-1password and --skip-1password cannot be used together"* ]]
}

@test "bootstrap: non-interactive default excludes 1Password from Brewfile" {
  run env HOME="$TEST_HOME" OSTYPE="darwin22" PATH="$MOCK_BIN_DIR:/usr/bin:/bin" \
    "$BOOTSTRAP_SCRIPT" --dry-run --no-input --skip-stow --skip-borders --skip-mise

  [ "$status" -eq 0 ]
  [[ "$output" == *"HOMEBREW_BUNDLE_CASK_SKIP=1password 1password-cli brew bundle"* ]]
  [[ "$output" == *"Skipping 1Password installation (non-interactive mode)"* ]]
}

@test "bootstrap: explicit 1Password install uses Brewfile once" {
  run env HOME="$TEST_HOME" OSTYPE="darwin22" PATH="$MOCK_BIN_DIR:/usr/bin:/bin" \
    "$BOOTSTRAP_SCRIPT" --dry-run --install-1password --skip-stow --skip-borders --skip-mise

  [ "$status" -eq 0 ]
  [[ "$output" == *"brew bundle --file"* ]]
  [[ "$output" != *"HOMEBREW_BUNDLE_CASK_SKIP="* ]]
  [[ "$output" != *"brew install --cask 1password"* ]]
}

@test "bootstrap: a run without --dry-run passes no extra arguments under macOS system bash" {
  # macOS ships bash 3.2, where expanding an empty array under `set -u` aborts.
  # PATH is limited to the system directories so `env bash` resolves to it.
  local repo="$TEST_HOME/repo"
  mkdir -p "$repo/scripts"
  cp "$BOOTSTRAP_SCRIPT" "$repo/bootstrap.sh"
  printf '%s\n' '#!/bin/sh' 'echo "stow.sh argc=$#"' > "$repo/stow.sh"
  printf '%s\n' '#!/bin/sh' 'echo "install-borders.sh argc=$#"' > "$repo/scripts/install-borders.sh"
  chmod +x "$repo/stow.sh" "$repo/scripts/install-borders.sh"
  mock_command "brew" 0 ""

  run env \
    HOME="$TEST_HOME" \
    OSTYPE="darwin22" \
    PATH="$MOCK_BIN_DIR:/usr/bin:/bin" \
    "$repo/bootstrap.sh" --no-input --skip-1password --skip-brewfile --skip-mise

  [ "$status" -eq 0 ] || { printf '%s\n' "$output"; return 1; }
  [[ "$output" == *"stow.sh argc=0"* ]]
  [[ "$output" == *"install-borders.sh argc=0"* ]]
  [[ "$output" == *"Bootstrap complete!"* ]]
}
