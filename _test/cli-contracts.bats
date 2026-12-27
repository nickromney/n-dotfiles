#!/usr/bin/env bats

setup() {
  export REPO_ROOT
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  export TEST_TMP_DIR
  TEST_TMP_DIR="$(mktemp -d)"
}

teardown() {
  rm -rf "$TEST_TMP_DIR"
}

assert_help_contract() {
  local script="$1"

  run "$REPO_ROOT/$script" --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"Usage:"* ]]
  [[ "$output" == *"Examples:"* ]]
}

write_mock_slicer_mac() {
  mkdir -p "$TEST_TMP_DIR/bin"
  cat >"$TEST_TMP_DIR/bin/slicer-mac" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$SLICER_MAC_CALL_LOG"
EOF
  chmod +x "$TEST_TMP_DIR/bin/slicer-mac"
}

prepare_browser_tools_fixture() {
  local version="$1"
  local fixture="$TEST_TMP_DIR/browser-tools"

  mkdir -p "$fixture/scripts/node_modules/commander" \
    "$fixture/scripts/node_modules/puppeteer-core" "$fixture/bin"
  cp "$REPO_ROOT/scripts/build-browser-tools.sh" "$fixture/scripts/"
  touch "$fixture/scripts/package.json"
  cat >"$fixture/bin/bun" <<'EOF'
#!/usr/bin/env bash
if [[ "$1" == "--version" ]]; then
  printf '%s\n' "$MOCK_BUN_VERSION"
  exit 0
fi
printf '%s\n' "$*" >> "$BUN_CALL_LOG"
EOF
  chmod +x "$fixture/bin/bun"

  export BROWSER_TOOLS_FIXTURE="$fixture"
  export MOCK_BUN_VERSION="$version"
  export BUN_CALL_LOG="$TEST_TMP_DIR/bun-calls.log"
}

@test "user-facing scripts expose help with examples" {
  local script
  scripts=(
    "bootstrap.sh"
    "bootstrap-omarchy.sh"
    "stow.sh"
    "setup-personal-mac.sh"
    "setup-ssh-from-1password.sh"
    "setup-gitconfig-from-1password.sh"
    "_macos/macos.sh"
    "scripts/audit.sh"
    "scripts/audit-harness-guides.sh"
    "scripts/audit-installed.sh"
    "scripts/audit-system-tools.sh"
    "scripts/macos-memory-report.sh"
    "scripts/install-borders.sh"
    "scripts/brew-update.sh"
    "scripts/update-all.sh"
    "scripts/cleanup-lima.sh"
    "scripts/cleanup-storage.sh"
    "scripts/cleanup-mise.sh"
    "macos-borders/.local/bin/borders"
    "scripts/configure-brave-memory.sh"
    "scripts/sync-private-harness-assets.sh"
    "scripts/build-browser-tools.sh"
    "scripts/configure-audio-priority-bar.sh"
    "scripts/check-1password-dev-tools.sh"
    "slicer-mac/check-slicer-version.sh"
    "slicer-mac/install-slicer-mac.sh"
    "slicer-mac/remove-slicer-mac.sh"
    "slicer-mac/restart-slicer-mac.sh"
  )

  for script in "${scripts[@]}"; do
    assert_help_contract "$script"
  done
}

@test "sync-private-harness-assets: documents every Nick Romney skill and the selected providers in global and Codex views" {
  run "$REPO_ROOT/scripts/sync-private-harness-assets.sh" --help

  [ "$status" -eq 0 ]
  [[ "$output" == *"Every nickromney skill is exposed to all three views"* ]]
  [[ "$output" == *"Josh Pigford, Matt Pocock, JSM, and pstack skills selected by load manifests are exposed to"* ]]
  [[ "$output" == *"the global and Codex views"* ]]
}

@test "restart-slicer-mac: execute restarts tray and daemon as the current user" {
  write_mock_slicer_mac

  run env \
    PATH="$TEST_TMP_DIR/bin:$PATH" \
    SLICER_MAC_CALL_LOG="$TEST_TMP_DIR/slicer-mac-calls.log" \
    "$REPO_ROOT/slicer-mac/restart-slicer-mac.sh" --execute

  [ "$status" -eq 0 ]
  [[ "$output" == *"slicer-mac service restart tray"* ]]
  [[ "$output" == *"slicer-mac service restart daemon"* ]]

  run cat "$TEST_TMP_DIR/slicer-mac-calls.log"
  [ "$status" -eq 0 ]
  [[ "$output" == *"service status tray"* ]]
  [[ "$output" == *"service status daemon"* ]]
  [[ "$output" == *"service restart tray"* ]]
  [[ "$output" == *"service restart daemon"* ]]
}

@test "restart-slicer-mac: rejects sudo/root because slicer-mac services are per-user" {
  mkdir -p "$TEST_TMP_DIR/bin"
  cat >"$TEST_TMP_DIR/bin/id" <<'EOF'
#!/usr/bin/env bash
if [[ "$1" == "-u" ]]; then
  echo 0
  exit 0
fi
command id "$@"
EOF
  chmod +x "$TEST_TMP_DIR/bin/id"

  run env PATH="$TEST_TMP_DIR/bin:$PATH" "$REPO_ROOT/slicer-mac/restart-slicer-mac.sh" --execute

  [ "$status" -eq 1 ]
  [[ "$output" == *"do not run this script with sudo"* ]]
  [[ "$output" == *"per-user launchd services"* ]]
  [[ "$output" == *"Run without sudo: ./restart-slicer-mac.sh --execute"* ]]
}

@test "brew-with-policy: help documents tap trust policy without requiring Homebrew" {
  run "$REPO_ROOT/scripts/brew-with-policy.sh" --help

  [ "$status" -eq 0 ]
  [[ "$output" == *"Usage:"* ]]
  [[ "$output" == *"Homebrew tap trust policy"* ]]
  [[ "$output" == *"HOMEBREW_NO_ENV_HINTS"* ]]
  [[ "$output" == *"Examples:"* ]]
}

@test "stow: list mode prints packages without touching the filesystem" {
  run "$REPO_ROOT/stow.sh" --list

  [ "$status" -eq 0 ]
  [[ "$output" == *"zsh"* ]]
  [[ "$output" == *"git"* ]]
  [[ "$output" == *"mise"* ]]
  [[ "$output" != *"vscode"* ]]
  [[ "$output" != *"factory"* ]]
  if [[ "$(uname -s)" == "Darwin" ]]; then
    [[ "$output" == *"audio-priority-bar"* ]]
  fi
}

@test "stow: rejects unknown packages" {
  run "$REPO_ROOT/stow.sh" --dry-run no-such-package

  [ "$status" -eq 1 ]
  [[ "$output" == *"Unknown stow package: no-such-package"* ]]
}

@test "install-borders: skips an absent sibling checkout" {
  run env \
    HOME="$TEST_TMP_DIR/home" \
    BORDERS_REPO="$TEST_TMP_DIR/missing-borders" \
    "$REPO_ROOT/scripts/install-borders.sh"

  [ "$status" -eq 0 ]
  [[ "$output" == *"checkout not found"* ]]
}

@test "install-borders: dry-run previews the sibling install" {
  local borders_repo="$TEST_TMP_DIR/borders"
  mkdir -p "$borders_repo"
  touch "$borders_repo/Makefile"

  run env \
    BORDERS_REPO="$borders_repo" \
    "$REPO_ROOT/scripts/install-borders.sh" --dry-run

  [ "$status" -eq 0 ]
  [[ "$output" == *"Would execute:"* ]]
  [[ "$output" == *"$borders_repo"* ]]
  [[ "$output" == *"install"* ]]
}

@test "build-browser-tools: dry-run prints the planned build commands" {
  run "$REPO_ROOT/scripts/build-browser-tools.sh" --dry-run --bin-dir "$TEST_TMP_DIR/bin"

  [ "$status" -eq 0 ]
  [[ "$output" == *"[dry-run] Would"* ]]
  [[ "$output" == *"$TEST_TMP_DIR/bin/browser-tools"* ]]
}

@test "build-browser-tools: rejects vulnerable Bun before installing or compiling" {
  prepare_browser_tools_fixture "1.4.3"

  run env PATH="$BROWSER_TOOLS_FIXTURE/bin:$PATH" \
    MOCK_BUN_VERSION="$MOCK_BUN_VERSION" BUN_CALL_LOG="$BUN_CALL_LOG" \
    "$BROWSER_TOOLS_FIXTURE/scripts/build-browser-tools.sh" --bin-dir "$TEST_TMP_DIR/out"

  [ "$status" -eq 1 ]
  [[ "$output" == *"Bun 1.4.3 is vulnerable"* ]]
  [ ! -e "$BUN_CALL_LOG" ]
}

@test "build-browser-tools: rejects the patched version's pre-release before compiling" {
  prepare_browser_tools_fixture "1.4.5-canary.1"

  run env PATH="$BROWSER_TOOLS_FIXTURE/bin:$PATH" \
    MOCK_BUN_VERSION="$MOCK_BUN_VERSION" BUN_CALL_LOG="$BUN_CALL_LOG" \
    "$BROWSER_TOOLS_FIXTURE/scripts/build-browser-tools.sh" --bin-dir "$TEST_TMP_DIR/out"

  [ "$status" -eq 1 ]
  [[ "$output" == *"Bun 1.4.5-canary.1 is a pre-release"* ]]
  [ ! -e "$BUN_CALL_LOG" ]
}

@test "build-browser-tools: rejects stable Bun releases older than the 1.4.5 fix" {
  for version in 0.9.9 1.3.99 1.4.0 1.4.4; do
    prepare_browser_tools_fixture "$version"

    run env PATH="$BROWSER_TOOLS_FIXTURE/bin:$PATH" \
      MOCK_BUN_VERSION="$MOCK_BUN_VERSION" BUN_CALL_LOG="$BUN_CALL_LOG" \
      "$BROWSER_TOOLS_FIXTURE/scripts/build-browser-tools.sh" --bin-dir "$TEST_TMP_DIR/out"

    [ "$status" -eq 1 ]
    [[ "$output" == *"Bun $version is vulnerable; Bun >=1.4.5 is required"* ]]
    [ ! -e "$BUN_CALL_LOG" ]
  done
}

@test "build-browser-tools: rejects later Bun pre-releases before installing or compiling" {
  prepare_browser_tools_fixture "1.5.0-canary.1"
  rm -rf "$BROWSER_TOOLS_FIXTURE/scripts/node_modules"

  run env PATH="$BROWSER_TOOLS_FIXTURE/bin:$PATH" \
    MOCK_BUN_VERSION="$MOCK_BUN_VERSION" BUN_CALL_LOG="$BUN_CALL_LOG" \
    "$BROWSER_TOOLS_FIXTURE/scripts/build-browser-tools.sh" --bin-dir "$TEST_TMP_DIR/out"

  [ "$status" -eq 1 ]
  [[ "$output" == *"Bun 1.5.0-canary.1 is a pre-release"* ]]
  [ ! -e "$BUN_CALL_LOG" ]
  [ ! -e "$TEST_TMP_DIR/out" ]
}

@test "build-browser-tools: rejects malformed Bun versions before compiling" {
  prepare_browser_tools_fixture "1.4"

  run env PATH="$BROWSER_TOOLS_FIXTURE/bin:$PATH" \
    MOCK_BUN_VERSION="$MOCK_BUN_VERSION" BUN_CALL_LOG="$BUN_CALL_LOG" \
    "$BROWSER_TOOLS_FIXTURE/scripts/build-browser-tools.sh" --bin-dir "$TEST_TMP_DIR/out"

  [ "$status" -eq 1 ]
  [[ "$output" == *"Unrecognized Bun version"* ]]
  [ ! -e "$BUN_CALL_LOG" ]
}

@test "build-browser-tools: permits Bun 1.4.5 to compile" {
  prepare_browser_tools_fixture "1.4.5"

  run env PATH="$BROWSER_TOOLS_FIXTURE/bin:$PATH" \
    MOCK_BUN_VERSION="$MOCK_BUN_VERSION" BUN_CALL_LOG="$BUN_CALL_LOG" \
    "$BROWSER_TOOLS_FIXTURE/scripts/build-browser-tools.sh" --bin-dir "$TEST_TMP_DIR/out"

  [ "$status" -eq 0 ]
  [[ "$output" == *"Built $TEST_TMP_DIR/out/browser-tools"* ]]
  run cat "$BUN_CALL_LOG"
  [ "$status" -eq 0 ]
  [[ "$output" == *"build "*"--compile"* ]]
}

@test "build-browser-tools: permits a later stable Bun release" {
  prepare_browser_tools_fixture "1.5.0"

  run env PATH="$BROWSER_TOOLS_FIXTURE/bin:$PATH" \
    MOCK_BUN_VERSION="$MOCK_BUN_VERSION" BUN_CALL_LOG="$BUN_CALL_LOG" \
    "$BROWSER_TOOLS_FIXTURE/scripts/build-browser-tools.sh" --bin-dir "$TEST_TMP_DIR/out"

  [ "$status" -eq 0 ]
  run cat "$BUN_CALL_LOG"
  [ "$status" -eq 0 ]
  [[ "$output" == *"build "*"--compile"* ]]
}

@test "build-browser-tools: fails clearly when Bun is missing" {
  run env PATH="/usr/bin:/bin" \
    "$REPO_ROOT/scripts/build-browser-tools.sh" --bin-dir "$TEST_TMP_DIR/out"

  [ "$status" -eq 1 ]
  [[ "$output" == *"bun is required to build browser-tools"* ]]
}

@test "sync-private-harness-assets: exposes selected Matt Pocock architecture skill idempotently" {
  local fixture="$TEST_TMP_DIR/dotfiles"
  local private="$TEST_TMP_DIR/harnesses-private"
  mkdir -p "$fixture/scripts" "$private/mattpocock/skills/improve-codebase-architecture" "$private/mattpocock/skills/claude-only" "$private/mattpocock/load"
  cp "$REPO_ROOT/scripts/sync-private-harness-assets.sh" "$fixture/scripts/"
  printf '%s\n' '# architecture' > "$private/mattpocock/skills/improve-codebase-architecture/SKILL.md"
  printf '%s\n' '# claude only' > "$private/mattpocock/skills/claude-only/SKILL.md"
  printf '%s\n' improve-codebase-architecture > "$private/mattpocock/load/global.txt"
  printf '%s\n' claude-only > "$private/mattpocock/load/claude.txt"

  run "$fixture/scripts/sync-private-harness-assets.sh" --dry-run
  [ "$status" -eq 0 ]
  [ ! -L "$fixture/codex/.codex/skills/improve-codebase-architecture" ]

  run "$fixture/scripts/sync-private-harness-assets.sh" --execute
  [ "$status" -eq 0 ]
  [ -f "$fixture/agents/.agents/skills/improve-codebase-architecture/SKILL.md" ]
  [ -f "$fixture/codex/.codex/skills/improve-codebase-architecture/SKILL.md" ]
  [ -f "$fixture/claude/.claude/skills/claude-only/SKILL.md" ]
  [ ! -e "$fixture/codex/.codex/skills/claude-only" ]

  run "$fixture/scripts/sync-private-harness-assets.sh" --execute
  [ "$status" -eq 0 ]
  [[ "$output" != *"INFO linked"* ]]
}

@test "sync-private-harness-assets: exposes only selected JSM skills" {
  local fixture="$TEST_TMP_DIR/dotfiles"
  local private="$TEST_TMP_DIR/harnesses-private"
  mkdir -p "$fixture/scripts" "$private/jsm/skills/extreme-software-optimization" "$private/jsm/skills/unselected" "$private/jsm/load"
  cp "$REPO_ROOT/scripts/sync-private-harness-assets.sh" "$fixture/scripts/"
  printf '%s\n' '# selected' > "$private/jsm/skills/extreme-software-optimization/SKILL.md"
  printf '%s\n' '# unselected' > "$private/jsm/skills/unselected/SKILL.md"
  printf '%s\n' extreme-software-optimization > "$private/jsm/load/global.txt"
  run "$fixture/scripts/sync-private-harness-assets.sh" --execute
  [ "$status" -eq 0 ]
  [ -f "$fixture/agents/.agents/skills/extreme-software-optimization/SKILL.md" ]
  [ -f "$fixture/codex/.codex/skills/extreme-software-optimization/SKILL.md" ]
  [ ! -e "$fixture/codex/.codex/skills/unselected" ]
}

@test "install-slicer-mac: --force never turns a dry run into an install, in either order" {
  mkdir -p "$TEST_TMP_DIR/bin" "$TEST_TMP_DIR/home"
  for tool in curl sudo slicer slicer-mac; do
    printf '%s\n' '#!/bin/sh' "echo \"$tool \$*\" >> \"$TEST_TMP_DIR/calls\"" > "$TEST_TMP_DIR/bin/$tool"
    chmod +x "$TEST_TMP_DIR/bin/$tool"
  done

  for flags in "--dry-run --force" "--force --dry-run" "--force"; do
    # shellcheck disable=SC2086 # flags are intentionally split
    run env HOME="$TEST_TMP_DIR/home" PATH="$TEST_TMP_DIR/bin:$PATH" \
      "$REPO_ROOT/slicer-mac/install-slicer-mac.sh" $flags
    [ "$status" -eq 0 ] || { printf '%s\n' "$flags: $output"; return 1; }
    [[ "$output" == *"[dry-run] --force would install over existing artifacts."* ]]
    [ ! -e "$TEST_TMP_DIR/calls" ] || { cat "$TEST_TMP_DIR/calls"; return 1; }
  done
}

# Fake curl, sudo, slicer and slicer-mac. $1 is the shell body curl runs for the
# download; it sees the real arguments and "$out", the -o destination if given.
prepare_slicer_install_mocks() {
  mkdir -p "$TEST_TMP_DIR/bin" "$TEST_TMP_DIR/home" "$TEST_TMP_DIR/tmp"
  cat >"$TEST_TMP_DIR/bin/curl" <<MOCK
#!/usr/bin/env bash
echo "curl \$*" >> "$TEST_TMP_DIR/calls"
fail=false out=/dev/stdout args=("\$@")
for ((i = 0; i < \${#args[@]}; i++)); do
  case "\${args[i]}" in
    --fail) fail=true ;;
    --*) ;;
    -*f*) fail=true ;;
    -o) out="\${args[i + 1]}" ;;
  esac
done
$1
MOCK
  printf '%s\n' '#!/bin/sh' "echo \"sudo \$*\" >> \"$TEST_TMP_DIR/calls\"; exec \"\$@\"" >"$TEST_TMP_DIR/bin/sudo"
  for tool in slicer slicer-mac; do
    printf '%s\n' '#!/bin/sh' "echo \"$tool \$*\" >> \"$TEST_TMP_DIR/calls\"; exit 1" >"$TEST_TMP_DIR/bin/$tool"
  done
  chmod +x "$TEST_TMP_DIR/bin/"*
}

run_slicer_install() {
  run env HOME="$TEST_TMP_DIR/home" TMPDIR="$TEST_TMP_DIR/tmp" PATH="$TEST_TMP_DIR/bin:$PATH" \
    "$REPO_ROOT/slicer-mac/install-slicer-mac.sh" --execute --force
}

@test "install-slicer-mac: a failed, partial or empty download never reaches the root shell" {
  local marker="$TEST_TMP_DIR/ran-as-root"
  # HTTP error (like real curl, only an error with --fail), cut-off transfer, empty body.
  local downloads=(
    "\$fail && exit 22; echo 'touch $marker' > \"\$out\""
    "echo 'touch $marker' > \"\$out\"; exit 18"
    ": > \"\$out\""
  )
  for download in "${downloads[@]}"; do
    rm -f "$TEST_TMP_DIR/calls"
    prepare_slicer_install_mocks "$download"
    run_slicer_install
    [ "$status" -ne 0 ]
    [ ! -e "$marker" ]
    # The refusal must come from the download, so curl ran and nothing after it did.
    [ "$(cut -d' ' -f1 "$TEST_TMP_DIR/calls")" = curl ] || { cat "$TEST_TMP_DIR/calls"; return 1; }
    [ -z "$(ls -A "$TEST_TMP_DIR/tmp")" ]
  done
}

@test "install-slicer-mac: a complete download runs once as root and is then removed" {
  prepare_slicer_install_mocks "echo 'echo ran >> $TEST_TMP_DIR/ran-as-root' > \"\$out\""
  run_slicer_install
  [ "$(cat "$TEST_TMP_DIR/ran-as-root")" = ran ]
  [[ "$(sed -n 2p "$TEST_TMP_DIR/calls")" == "sudo bash "* ]]
  [ "$(sed -n 3p "$TEST_TMP_DIR/calls")" = "slicer version" ]
  [ -z "$(ls -A "$TEST_TMP_DIR/tmp")" ]
}
