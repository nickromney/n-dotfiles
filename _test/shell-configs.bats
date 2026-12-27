#!/usr/bin/env bats
# Tests for shell configuration files (bashrc, zshrc)

setup() {
  # Save original PATH for BATS to use
  export ORIGINAL_PATH="$PATH"

  # Create a temporary home directory for testing
  export TEST_HOME="$BATS_TEST_TMPDIR/home"
  mkdir -p "$TEST_HOME"

  # Mock bin directory for fake commands
  export MOCK_BIN_DIR="$BATS_TEST_TMPDIR/bin"
  mkdir -p "$MOCK_BIN_DIR"

  # Set up test environment
  export HOME="$TEST_HOME"
  export DOTFILES_DIR="$BATS_TEST_DIRNAME/.."

  # zshrc/bashrc honour $XDG_CACHE_HOME when set, so without this override
  # a real value inherited from the outer shell (common in dev environments)
  # makes tested configs write cache files outside $TEST_HOME entirely —
  # both escaping test isolation and leaking into the real cache dir.
  export XDG_CACHE_HOME="$TEST_HOME/.cache"
}

teardown() {
  # Restore original PATH so BATS can find system commands
  export PATH="$ORIGINAL_PATH"

  # Clean up
  rm -rf "$TEST_HOME"
  rm -rf "$MOCK_BIN_DIR"
}

mock_mise_activation() {
  mkdir -p "$HOME/.local/bin"
  # Keep the synthetic shim PATH independent of the host's selected mise tools.
  # The user-bin bootstrap selects this mock after Homebrew changes PATH.
  cat > "$HOME/.local/bin/mise" <<'EOF'
#!/bin/sh
case "$1 $2" in
  'activate bash'|'activate zsh') exit 0 ;;
  *) exit 1 ;;
esac
EOF
  chmod +x "$HOME/.local/bin/mise"
}

# ============================================================================
# Bash Tests
# ============================================================================

@test "bashrc: can be sourced without errors" {
  # Source bashrc in a subshell to avoid affecting test environment
  run bash -c "source $DOTFILES_DIR/bash/.bashrc 2>&1"
  [ "$status" -eq 0 ]
}

@test "bashrc: syntax check passes" {
  run bash -n "$DOTFILES_DIR/bash/.bashrc"
  [ "$status" -eq 0 ]
}

@test "bashrc: PATH deduplication works" {
  # Create a PATH with duplicates
  export PATH="/usr/bin:/usr/local/bin:/usr/bin:/opt/homebrew/bin:/usr/local/bin"

  # Source bashrc and check PATH deduplication
  result=$(/bin/bash -c "
    export PATH='$PATH'
    source $DOTFILES_DIR/bash/.bashrc 2>/dev/null
    echo \$PATH
  ")

  # Count occurrences of /usr/bin (should only appear once)
  count=$(echo "$result" | tr ':' '\n' | grep -c '^/usr/bin$')
  [ "$count" -eq 1 ]
}

@test "bashrc: PATH has no trailing colon" {
  result=$(/bin/bash -c "
    export PATH='/usr/bin:/usr/local/bin'
    source $DOTFILES_DIR/bash/.bashrc 2>/dev/null
    echo \$PATH
  ")

  # PATH should not end with a colon
  [[ ! "$result" =~ :$ ]]
  echo "PATH=$result"
}

@test "bashrc: kubectl aliases only created when kubectl exists" {
  # Test without kubectl
  run bash -c "
    export PATH='$MOCK_BIN_DIR:/usr/bin:/bin'
    source $DOTFILES_DIR/bash/.bashrc 2>/dev/null
    type k 2>&1
  "
  [ "$status" -ne 0 ]

  # Create mock kubectl with completion
  cat > "$MOCK_BIN_DIR/kubectl" << 'EOF'
#!/bin/bash
if [[ "$1" == "completion" && "$2" == "bash" ]]; then
  echo "# kubectl bash completion mock"
  echo "complete -F __start_kubectl kubectl"
  echo "__start_kubectl() { :; }"
else
  echo "mocked kubectl"
fi
EOF
  chmod +x "$MOCK_BIN_DIR/kubectl"

  # Test with kubectl - source should work (alias might not be testable in subshell)
  run bash -c "
    export PATH='$MOCK_BIN_DIR:/usr/bin:/bin'
    export DOTFILES_DIR='$DOTFILES_DIR'
    source $DOTFILES_DIR/bash/.bashrc 2>/dev/null
    echo 'sourced successfully'
  "
  [ "$status" -eq 0 ]
  [[ "$output" =~ "sourced successfully" ]]
}

@test "bashrc: mise only initialized when mise exists" {
  # Test without mise - should not error
  run bash -c "
    source $DOTFILES_DIR/bash/.bashrc 2>&1
  "
  [ "$status" -eq 0 ]

  # Mock mise in ~/.local/bin, which bashrc puts ahead of Homebrew, so the
  # mock is the mise that bashrc finds. Its output proves it was evaluated.
  mkdir -p "$HOME/.local/bin"
  cat > "$HOME/.local/bin/mise" << 'EOF'
#!/bin/bash
if [[ "$1" == "activate" && "$2" == "bash" ]]; then
  echo "export MISE_MOCK_ACTIVATED=1"
fi
EOF
  chmod +x "$HOME/.local/bin/mise"

  run bash -c "
    source $DOTFILES_DIR/bash/.bashrc 2>/dev/null
    echo \"activated=\${MISE_MOCK_ACTIVATED:-0}\"
  "
  [ "$status" -eq 0 ]
  [[ "$output" == *"activated=1"* ]]
}

@test "zshrc: can be sourced without errors" {
  # Source zshrc in a subshell
  run zsh -c "source $DOTFILES_DIR/zsh/.zshrc 2>&1"
  [ "$status" -eq 0 ]
}

@test "zshrc: syntax check passes" {
  run zsh -n "$DOTFILES_DIR/zsh/.zshrc"
  [ "$status" -eq 0 ]
}

@test "zshrc: does not execute codex while starting a shell" {
  local marker="$TEST_HOME/codex-called"
  cat >"$MOCK_BIN_DIR/codex" <<EOF
#!/usr/bin/env bash
touch "$marker"
EOF
  chmod +x "$MOCK_BIN_DIR/codex"

  run env \
    HOME="$TEST_HOME" \
    XDG_CACHE_HOME="$XDG_CACHE_HOME" \
    PATH="$MOCK_BIN_DIR:/usr/bin:/bin" \
    zsh -c "source $DOTFILES_DIR/zsh/.zshrc"

  [ "$status" -eq 0 ]
  [ ! -e "$marker" ]
}

@test "zoxide: cross-platform shell dependency is managed by mise only" {
  run grep -Eq '^zoxide = "[^"]+"' "$DOTFILES_DIR/mise/.config/mise/config.toml"
  [ "$status" -eq 0 ]

  run grep -Eq '^brew "zoxide"' "$DOTFILES_DIR/Brewfile"
  [ "$status" -ne 0 ]

  run grep -Eq '^brew "zoxide"' "$DOTFILES_DIR/Brewfile.posix"
  [ "$status" -ne 0 ]
}

@test "zshrc: PATH deduplication works" {
  # Create a PATH with duplicates
  export PATH="/usr/bin:/usr/local/bin:/usr/bin:/opt/homebrew/bin:/usr/local/bin"

  # Source zshrc and check PATH deduplication
  result=$(/bin/zsh -c "
    export PATH='$PATH'
    source $DOTFILES_DIR/zsh/.zshrc 2>/dev/null
    echo \$PATH
  ")

  # Count occurrences of /usr/bin (should only appear once)
  count=$(echo "$result" | tr ':' '\n' | grep -c '^/usr/bin$')
  [ "$count" -eq 1 ]
}

@test "both configs: add the Silo CLI directory when installed" {
  local silo_bin="$HOME/Library/Application Support/com.silo.desktop/bin"
  mkdir -p "$silo_bin"

  result=$(bash -c "
    export PATH='/usr/bin:/bin'
    source '$DOTFILES_DIR/bash/.bashrc' 2>/dev/null
    echo \$PATH
  ")
  [[ ":$result:" == *":$silo_bin:"* ]]

  result=$(zsh -c "
    export PATH='/usr/bin:/bin'
    source '$DOTFILES_DIR/zsh/.zshrc' 2>/dev/null
    echo \$PATH
  ")
  [[ ":$result:" == *":$silo_bin:"* ]]
}

@test "zshrc: PATH has no trailing colon" {
  result=$(/bin/zsh -c "
    export PATH='/usr/bin:/usr/local/bin'
    source $DOTFILES_DIR/zsh/.zshrc 2>/dev/null
    echo \$PATH
  ")

  # PATH should not end with a colon
  [[ ! "$result" =~ :$ ]]
  echo "PATH=$result"
}

@test "zshrc: uses compdef not complete for kubectl" {
  # Check that zshrc uses compdef (zsh) not complete (bash)
  run grep -q "complete -F" "$DOTFILES_DIR/zsh/.zshrc"
  [ "$status" -ne 0 ]

  run grep -q "compdef" "$DOTFILES_DIR/zsh/.zshrc"
  [ "$status" -eq 0 ]
}

@test "zshrc: prepends docker completions directory to fpath when present" {
  mkdir -p "$HOME/.docker/completions"
  touch "$HOME/.docker/completions/_docker"

  result=$(/bin/zsh -c "
    export HOME='$HOME'
    export DOTFILES_DIR='$DOTFILES_DIR'
    source $DOTFILES_DIR/zsh/.zshrc 2>/dev/null
    print -r -- \$fpath[1]
  ")

  [ "$result" = "$HOME/.docker/completions" ]
}

@test "zshrc: direnv only initialized when direnv exists" {
  # Test without direnv - should not error
  run zsh -c "
    source $DOTFILES_DIR/zsh/.zshrc 2>&1
  "
  [ "$status" -eq 0 ]

  # Mock direnv in ~/.local/bin, which zshrc puts ahead of Homebrew, so the
  # mock is the direnv that zshrc finds. Its output proves it was evaluated.
  mkdir -p "$HOME/.local/bin"
  cat > "$HOME/.local/bin/direnv" << 'EOF'
#!/bin/bash
if [[ "$1" == "hook" ]]; then
  echo "export DIRENV_MOCK_HOOKED=1"
fi
EOF
  chmod +x "$HOME/.local/bin/direnv"
  # The first run may have cached a hook from a direnv installed on the host.
  rm -f "$XDG_CACHE_HOME/zsh-init/direnv.zsh"

  run zsh -c "
    source $DOTFILES_DIR/zsh/.zshrc >/dev/null 2>&1
    echo \"hooked=\${DIRENV_MOCK_HOOKED:-0}\"
  "
  [ "$status" -eq 0 ]
  [[ "$output" == *"hooked=1"* ]]
}

@test "zshrc: brew only called when brew exists" {
  # Test without brew - should not error
  run zsh -c "
    source $DOTFILES_DIR/zsh/.zshrc 2>&1
  "
  [ "$status" -eq 0 ]

  # Should not try to call brew --prefix
  [[ ! "$output" =~ "brew: command not found" ]]
}

@test "zshrc: starship only initialized when starship exists" {
  local zsh_bin tool
  zsh_bin="$(command -v zsh)"
  # Keep optional host tools and mise shims outside this command fixture.
  for tool in cat chmod date dirname grep head id ln locale mkdir mktemp mv rm sed sort tr uname wc; do
    ln -s "$(command -v "$tool")" "$MOCK_BIN_DIR/$tool"
  done
  mkdir -p "$HOME/.linuxbrew/bin"
  cat > "$HOME/.linuxbrew/bin/brew" <<'EOF'
#!/bin/sh
if [ "$1" = shellenv ]; then
  printf 'export PATH="%s"\n' "$MOCK_BIN_DIR"
fi
EOF
  chmod +x "$HOME/.linuxbrew/bin/brew"

  # shellcheck disable=SC2016 # The child Zsh expands its config argument and marker.
  run env PATH="$MOCK_BIN_DIR" "$zsh_bin" -f -c \
    'OSTYPE=linux-gnu; source "$1"; print -r -- "${STARSHIP_FIXTURE_INITIALIZED:-absent}"' \
    zsh "$DOTFILES_DIR/zsh/.zshrc"
  [ "$status" -eq 0 ]
  [ "$output" = absent ]
  [ ! -e "$XDG_CACHE_HOME/zsh-init/starship.zsh" ]

  # The config's user-bin bootstrap must find Starship after brew changes PATH.
  mkdir -p "$HOME/.local/bin"
  cat > "$HOME/.local/bin/starship" <<'EOF'
#!/bin/sh
[ "$1 $2" = 'init zsh' ] || exit 1
printf 'export STARSHIP_FIXTURE_INITIALIZED=initialized\n'
EOF
  chmod +x "$HOME/.local/bin/starship"

  # shellcheck disable=SC2016 # The child Zsh expands its config argument and marker.
  run env PATH="$MOCK_BIN_DIR" "$zsh_bin" -f -c \
    'OSTYPE=linux-gnu; source "$1"; print -r -- "${STARSHIP_FIXTURE_INITIALIZED:-absent}"' \
    zsh "$DOTFILES_DIR/zsh/.zshrc"
  [ "$status" -eq 0 ]
  [ "$output" = initialized ]
  [ -f "$XDG_CACHE_HOME/zsh-init/starship.zsh" ]
}

# ============================================================================
# Performance Regression Tests
# ============================================================================

@test "zshrc: does not call brew --prefix directly (uses cached BREW_PREFIX)" {
  # grep for $(brew --prefix) patterns - should not exist in zshrc
  # BREW_PREFIX should be set once in the Homebrew section and reused
  run grep -F -c "\$(brew --prefix)" "$DOTFILES_DIR/zsh/.zshrc"

  # Should find 0 occurrences
  [ "$output" = "0" ] || [ "$status" -eq 1 ]  # grep returns 1 when no matches
}

@test "zshrc: uses _cache_init for tool initialization" {
  # Verify key tools use the caching mechanism
  run grep -c '_cache_init starship' "$DOTFILES_DIR/zsh/.zshrc"
  [ "$output" = "1" ]

  run grep -c '_cache_init zoxide' "$DOTFILES_DIR/zsh/.zshrc"
  [ "$output" = "1" ]

  run grep -c '_cache_init kubectl' "$DOTFILES_DIR/zsh/.zshrc"
  [ "$output" = "1" ]

  run grep -c '_cache_init fzf' "$DOTFILES_DIR/zsh/.zshrc"
  [ "$output" = "1" ]

  # mise is deliberately NOT cached: mise activate's output bakes in a
  # literal PATH snapshot from generation time, so caching it would freeze
  # PATH to whatever it was on first run (see the dedicated regression test
  # "zshrc: does not cache mise activate output to a file").
  run grep -c '_cache_init mise' "$DOTFILES_DIR/zsh/.zshrc"
  [ "$output" = "0" ]
}

@test "zshrc: interactive startup caches tool initialization and activates mise each time" {
  local zdotdir="$HOME/zdotdir"
  mkdir -p "$zdotdir" "$HOME/.local/bin"
  ln -s "$DOTFILES_DIR/zsh/.zshrc" "$zdotdir/.zshrc"
  ln -s "$DOTFILES_DIR/zsh/.zshenv" "$zdotdir/.zshenv"

  cat > "$HOME/.local/bin/starship" <<'EOF'
#!/bin/sh
printf '%s\n' called >> "$HOME/starship-calls"
EOF
  cat > "$HOME/.local/bin/mise" <<'EOF'
#!/bin/sh
printf '%s\n' called >> "$HOME/mise-calls"
EOF
  chmod +x "$HOME/.local/bin/starship" "$HOME/.local/bin/mise"

  for _ in 1 2; do
    run env HOME="$HOME" DOTFILES_DIR="$DOTFILES_DIR" ZDOTDIR="$zdotdir" \
      TERM=xterm-256color PATH=/usr/bin:/bin zsh -i <<< 'exit'
    [ "$status" -eq 0 ]
  done

  [ "$(wc -l < "$HOME/starship-calls" | tr -d ' ')" -eq 1 ]
  [ "$(wc -l < "$HOME/mise-calls" | tr -d ' ')" -eq 2 ]
}

@test "zshrc: opt-in command-mode startup benchmark under 125ms" {
  [[ "${DOTFILES_BENCHMARK:-}" == "1" ]] || skip "Set DOTFILES_BENCHMARK=1 to run the load-sensitive benchmark"

  # Detect a suitable 'time' command with -p (POSIX) support
  local -a time_cmd=()
  if command -v gtime >/dev/null 2>&1 && gtime -p true 2>/dev/null; then
    time_cmd=(gtime -p)
  elif /usr/bin/time -p true 2>/dev/null; then
    time_cmd=(/usr/bin/time -p)
  else
    skip "No suitable 'time' command with -p flag available"
  fi

  local zdotdir="$HOME/zdotdir"
  mkdir -p "$zdotdir"
  ln -sf "$DOTFILES_DIR/zsh/.zshrc" "$zdotdir/.zshrc"
  if [ -f "$DOTFILES_DIR/zsh/.zshenv" ]; then
    ln -sf "$DOTFILES_DIR/zsh/.zshenv" "$zdotdir/.zshenv"
  fi

  local -a zsh_cmd=(
    env
    HOME="$HOME"
    DOTFILES_DIR="$DOTFILES_DIR"
    ZDOTDIR="$zdotdir"
    TERM="xterm-256color"
    zsh -i -c exit
  )

  # Warm the command-mode startup path before measuring.
  run "${zsh_cmd[@]}"
  [ "$status" -eq 0 ]

  # Run 3 times and take the average
  local total=0
  local runs=3

  local run_idx
  for ((run_idx = 1; run_idx <= runs; run_idx++)); do
    # $TIME_CMD outputs: real X.XX
    local time_output
    time_output=$("${time_cmd[@]}" "${zsh_cmd[@]}" 2>&1 >/dev/null)
    local real_time
    real_time=$(echo "$time_output" | grep '^real' | awk '{print $2}')
    # Convert to milliseconds
    local ms
    ms=$(echo "$real_time" | awk '{printf "%.0f", $1 * 1000}')
    total=$((total + ms))
  done

  local avg_ms=$((total / runs))
  echo "Average startup time: ${avg_ms}ms over $runs runs (threshold: 125ms)"

  # Assert under 125ms
  [ "$avg_ms" -lt 125 ]
}


# ============================================================================
# Common Tests (both bash and zsh)
# ============================================================================

@test "both configs: add mise shims to PATH before Homebrew path" {
  mkdir -p "$HOME/.local/share/mise/shims"
  mock_mise_activation

  # Test bash
  result=$(bash -c "
    export PATH='/opt/homebrew/bin:/usr/bin:/bin'
    source $DOTFILES_DIR/bash/.bashrc 2>/dev/null
    echo \$PATH
  ")
  [[ "$result" == *"mise/shims"* ]]
  bash_shims_index=$(echo "$result" | tr ':' '\n' | nl -ba | awk '$2 ~ /mise\/shims$/ {print $1; exit}')
  bash_brew_index=$(echo "$result" | tr ':' '\n' | nl -ba | awk '$2 == "/opt/homebrew/bin" {print $1; exit}')
  [ -n "$bash_shims_index" ]
  [ -n "$bash_brew_index" ]
  [ "$bash_shims_index" -lt "$bash_brew_index" ]

  # Test zsh
  result=$(zsh -c "
    export PATH='/opt/homebrew/bin:/usr/bin:/bin'
    source $DOTFILES_DIR/zsh/.zshrc 2>/dev/null
    echo \$PATH
  ")
  [[ "$result" == *"mise/shims"* ]]
  zsh_shims_index=$(echo "$result" | tr ':' '\n' | nl -ba | awk '$2 ~ /mise\/shims$/ {print $1; exit}')
  zsh_brew_index=$(echo "$result" | tr ':' '\n' | nl -ba | awk '$2 == "/opt/homebrew/bin" {print $1; exit}')
  [ -n "$zsh_shims_index" ]
  [ -n "$zsh_brew_index" ]
  [ "$zsh_shims_index" -lt "$zsh_brew_index" ]
}

@test "both configs: prefer mise and keep Arkade as the final PATH fallback" {
  mkdir -p "$HOME/.local/share/mise/shims" "$HOME/.arkade/bin"
  mock_mise_activation
  printf '%s\n' '#!/usr/bin/env bash' > "$HOME/.local/share/mise/shims/gh"
  printf '%s\n' '#!/usr/bin/env bash' > "$HOME/.arkade/bin/gh"
  chmod +x "$HOME/.local/share/mise/shims/gh" "$HOME/.arkade/bin/gh"
  local inherited_path="$HOME/.arkade/bin:/opt/homebrew/bin:/usr/bin:/bin"

  result=$(bash -c "
    export PATH='$inherited_path'
    source $DOTFILES_DIR/bash/.bashrc 2>/dev/null
    printf '%s\n%s\n' \"\$PATH\" \"\$(command -v gh)\"
  ")
  local bash_path="${result%%$'\n'*}"
  local bash_gh="${result#*$'\n'}"
  [ "${bash_path##*:}" = "$HOME/.arkade/bin" ]
  [ "$bash_gh" = "$HOME/.local/share/mise/shims/gh" ]

  result=$(zsh -c "
    export PATH='$inherited_path'
    source $DOTFILES_DIR/zsh/.zshrc 2>/dev/null
    printf '%s\n%s\n' \"\$PATH\" \"\$(command -v gh)\"
  ")
  local zsh_path="${result%%$'\n'*}"
  local zsh_gh="${result#*$'\n'}"
  [ "${zsh_path##*:}" = "$HOME/.arkade/bin" ]
  [ "$zsh_gh" = "$HOME/.local/share/mise/shims/gh" ]
}

@test "gitconfig: GitHub credential helper resolves gh portably from PATH" {
  run git config --file "$DOTFILES_DIR/git/.gitconfig" --get-all credential.https://github.com.helper

  [ "$status" -eq 0 ]
  [[ "$output" == *'!gh auth git-credential'* ]]
  [[ "$output" != *'/Users/'* ]]
}

@test "zshrc: does not cache mise activate output to a file" {
  # mise activate's output bakes in a literal `export PATH='...'` snapshot
  # of the PATH at generation time, so caching it (like starship/direnv/etc)
  # would freeze PATH to whatever it was on first run instead of
  # recomputing it fresh each shell.
  run zsh -c "source $DOTFILES_DIR/zsh/.zshrc 2>&1"
  [ "$status" -eq 0 ]
  [ ! -f "$XDG_CACHE_HOME/zsh-init/mise.zsh" ]
}

@test "both configs: set EDITOR to nvim" {
  # Test bash
  result=$(bash -c "
    source $DOTFILES_DIR/bash/.bashrc 2>/dev/null
    echo \$EDITOR
  ")
  [[ "$result" == "nvim" ]]

  # Test zsh
  result=$(zsh -c "
    source $DOTFILES_DIR/zsh/.zshrc 2>/dev/null
    echo \$EDITOR
  ")
  [[ "$result" == "nvim" ]]
}

@test "both configs: history settings are configured" {
  # Test bash
  result=$(bash -c "
    source $DOTFILES_DIR/bash/.bashrc 2>/dev/null
    echo \$HISTSIZE
  ")
  [ "$result" -eq 100000 ]

  # Test zsh
  result=$(zsh -c "
    source $DOTFILES_DIR/zsh/.zshrc 2>/dev/null
    echo \$HISTSIZE
  ")
  [ "$result" -eq 100000 ]
}

@test "shell configs add user bin when PATH contains a longer matching directory" {
  mkdir -p "$HOME/.local/bin" "$HOME/.local/bin-extra"
  for shell in bash zsh; do
    command -v "$shell" >/dev/null || continue
    # shellcheck disable=SC2016 # Variables are expanded in the child shell.
    run env PATH="$HOME/.local/bin-extra:/usr/bin:/bin" "$shell" -c 'source "$DOTFILES_DIR/$1/.$1rc" >/dev/null 2>&1; printf "%s" "$PATH"' _ "$shell"
    [ "$status" -eq 0 ]
    [[ ":$output:" == *":$HOME/.local/bin:"* ]]
  done
}

# Interactive shell with a stub kubectl and no DOTFILES_DIR. ~/.local/bin is left
# out of the starting PATH so the configs put it, and the stub, first.
run_with_stub_kubectl() { # <shell> <commands>
  mkdir -p "$HOME/.local/bin"
  cat > "$HOME/.local/bin/kubectl" <<'EOF'
#!/bin/sh
[ "$1" = completion ] || exit 0
case "$2" in
  bash) echo '__start_kubectl() { :; }' ;;
  zsh) echo '_kubectl() { :; }' ;;
esac
EOF
  chmod +x "$HOME/.local/bin/kubectl"
  ln -sf "$DOTFILES_DIR/bash/.bashrc" "$HOME/.bashrc"
  ln -sf "$DOTFILES_DIR/zsh/.zshrc" "$HOME/.zshrc"
  run env -u DOTFILES_DIR -u ZDOTDIR HOME="$HOME" TERM=xterm-256color \
    PATH="/usr/bin:/bin" "$1" -i <<< "$2; exit"
}

# The shells may echo their input, so the markers are split to match only real output.
K_ALIAS='alias k >/dev/null 2>&1 && echo "alias"=yes || echo "alias"=no'
K_COMPLETION_BASH='complete -p k >/dev/null 2>&1 && echo "completion"=yes || echo "completion"=no'
# shellcheck disable=SC2016 # Expanded by the child zsh.
K_COMPLETION_ZSH='(( ${+_comps[k]} )) && echo "completion"=yes || echo "completion"=no'

@test "both configs: without the checkout at the default path, k has no alias and no completion" {
  mock_mise_activation
  for shell in bash zsh; do
    completion="$K_COMPLETION_BASH"
    [ "$shell" = bash ] || completion="$K_COMPLETION_ZSH"
    run_with_stub_kubectl "$shell" "command -v kubectl; $K_ALIAS; $completion"
    [ "$status" -eq 0 ]
    [[ "$output" == *"$HOME/.local/bin/kubectl"* ]] || { printf '%s\n' "$shell: $output"; return 1; }
    [[ "$output" != *"kubectl-aliases.sh"* ]] || { printf '%s\n' "$shell: $output"; return 1; }
    [[ "$output" == *"alias=no"* ]] || { printf '%s\n' "$shell: $output"; return 1; }
    [[ "$output" == *"completion=no"* ]] || { printf '%s\n' "$shell: $output"; return 1; }
  done
}

@test "both configs: with the checkout at the default path, k has its alias and completion" {
  mock_mise_activation
  mkdir -p "$HOME/Developer/personal"
  ln -s "$DOTFILES_DIR" "$HOME/Developer/personal/n-dotfiles"
  for shell in bash zsh; do
    completion="$K_COMPLETION_BASH"
    [ "$shell" = bash ] || completion="$K_COMPLETION_ZSH"
    run_with_stub_kubectl "$shell" "$K_ALIAS; $completion"
    [ "$status" -eq 0 ]
    [[ "$output" == *"alias=yes"* ]] || { printf '%s\n' "$shell: $output"; return 1; }
    [[ "$output" == *"completion=yes"* ]] || { printf '%s\n' "$shell: $output"; return 1; }
  done
}
