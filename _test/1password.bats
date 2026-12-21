#!/usr/bin/env bats

load helpers/mocks

setup() {
  # Create a temporary directory for testing
  TEST_DIR="$(mktemp -d)"
  export TEST_DIR
  export HOME="$TEST_DIR/home"
  export MOCK_BIN_DIR="$TEST_DIR/bin"
  export PATH="$MOCK_BIN_DIR:$PATH"

  # Create necessary directories
  mkdir -p "$HOME/.ssh"
  mkdir -p "$HOME/Developer/work"
  mkdir -p "$MOCK_BIN_DIR"

  # Create a basic .gitconfig for testing
  cat > "$HOME/.gitconfig" <<'EOF'
[user]
  name = Test User
  email = test@example.com

[includeIf "gitdir:~/Developer/work/"]
  path = ~/Developer/work/.gitconfig_include
EOF

  # Mock the op command
  create_mock_op

  # Mock git command for config validation
  cat > "$MOCK_BIN_DIR/git" <<'EOF'
#!/bin/bash
if [[ "$1" == "config" ]] && [[ "$2" == "--file="* ]] && [[ "$3" == "--list" ]]; then
  exit 0  # Config is valid
fi
exit 1
EOF
  chmod +x "$MOCK_BIN_DIR/git"
}

teardown() {
  rm -rf "$TEST_DIR"
}

create_mock_op() {
  cat > "$MOCK_BIN_DIR/op" <<'EOF'
#!/bin/bash
# Mock 1Password CLI

# Handle account list (checking if signed in)
if [[ "$1" == "account" ]] && [[ "$2" == "list" ]]; then
  echo "Account ID: test-account"
  exit 0
fi

# Handle item get
if [[ "$1" == "item" ]] && [[ "$2" == "get" ]]; then
  item_name="$3"
  vault=""

  # Parse vault if provided
  for arg in "$@"; do
    if [[ "$arg" == "--vault="* ]]; then
      vault="${arg#--vault=}"
    fi
  done

  # Simulate items that exist in 1Password
  case "$item_name" in
    "~/.ssh/config")
      if [[ "$@" == *"--fields"* ]] && [[ "$@" == *"notes"* ]]; then
        jq -Rs '{value: .}' <<'CONFIG'
Host *
  IdentityAgent "~/.1password/agent.sock"
Include ~/.ssh/config.d/*.conf
Include ~/.ssh/config.d/*/*.conf
CONFIG
      else
        echo "~/.ssh/config found"
      fi
      exit 0
      ;;
    "~/.ssh/config.d/personal.conf")
      if [[ "$@" == *"--fields"* ]] && [[ "$@" == *"notes"* ]]; then
        jq -Rs '{value: .}' <<'CONFIG'
Host github.com
  HostName github.com
  User git
  IdentityFile ~/.ssh/personal_github_authentication.pub
  IdentitiesOnly yes
CONFIG
      else
        echo "~/.ssh/config.d/personal.conf found"
      fi
      exit 0
      ;;
    "work .gitconfig_include")
      if [[ "$@" == *"--fields"* ]] && [[ "$@" == *"notes"* ]]; then
        jq -Rs '{value: .}' <<'GITCONFIG'
[url "github-work:OrgName/"]
  insteadOf = git@github.com:OrgName/
  insteadOf = https://github.com/OrgName/

[url "git@ado-work-2025-client-2:v3/ORG/PROJECT/"]
  insteadOf = git@ssh.dev.azure.com:v3/ORG/PROJECT/

[user]
  email = work@example.com
GITCONFIG
      else
        echo "work .gitconfig_include found"
      fi
      exit 0
      ;;
    "personal_github_authentication"|"personal_github_signing"|"work_2024_client_1_aws"|"work_2025_client_1_github")
      echo "$item_name found"
      exit 0
      ;;
    *)
      echo "ERROR: Item not found: $item_name" >&2
      exit 1
      ;;
  esac
fi

# Handle signin
if [[ "$1" == "signin" ]]; then
  echo "export OP_SESSION_test='mock-session-token'"
  exit 0
fi

echo "Unhandled op command: $@" >&2
exit 1
EOF
  chmod +x "$MOCK_BIN_DIR/op"
}

# Tests for setup-ssh-from-1password.sh

@test "SSH setup: preserves existing config and adds profile vault idempotently" {
  cd "$TEST_DIR"
  cp "${BATS_TEST_DIRNAME}/../setup-ssh-from-1password.sh" .
  mkdir -p "$HOME/.config/1Password/ssh" "$HOME/.ssh/config.d"
  printf 'Host custom\n  HostName custom.example\n' > "$HOME/.ssh/config"
  printf 'existing fragment\n' > "$HOME/.ssh/config.d/work-2024-client-1.conf"
  printf 'existing public key\n' > "$HOME/.ssh/work_2024_client_1_aws.pem.pub"
  printf '[[ssh-keys]]\nvault = "Private"\n' > "$HOME/.config/1Password/ssh/agent.toml"

  run ./setup-ssh-from-1password.sh --profile work-2024-client-1 --dry-run --no-input
  [ "$status" -eq 0 ]
  [[ "$output" == *"Will preserve existing SSH base config"* ]]
  run grep -q 'Work 2024 Client 1' "$HOME/.config/1Password/ssh/agent.toml"
  [ "$status" -ne 0 ]

  run ./setup-ssh-from-1password.sh --profile work-2024-client-1 --no-input
  [ "$status" -eq 0 ]
  [ "$(cat "$HOME/.ssh/config")" = $'Host custom\n  HostName custom.example' ]
  grep -q 'vault = "Private"' "$HOME/.config/1Password/ssh/agent.toml"
  grep -q 'vault = "Work 2024 Client 1"' "$HOME/.config/1Password/ssh/agent.toml"

  run ./setup-ssh-from-1password.sh --profile work-2024-client-1 --no-input
  [ "$status" -eq 0 ]
  [ "$(grep -c 'vault = "Work 2024 Client 1"' "$HOME/.config/1Password/ssh/agent.toml")" -eq 1 ]
}

@test "SSH setup: new agent config retains default vaults and honors XDG_CONFIG_HOME" {
  cd "$TEST_DIR"
  cp "${BATS_TEST_DIRNAME}/../setup-ssh-from-1password.sh" .
  export XDG_CONFIG_HOME="$TEST_DIR/xdg"
  mkdir -p "$HOME/.ssh/config.d"
  printf 'existing\n' > "$HOME/.ssh/config"
  printf 'existing\n' > "$HOME/.ssh/config.d/work-2024-client-1.conf"
  printf 'existing\n' > "$HOME/.ssh/work_2024_client_1_aws.pem.pub"

  run ./setup-ssh-from-1password.sh --profile work-2024-client-1 --no-input
  [ "$status" -eq 0 ]
  for vault in Private Personal Employee 'Work 2024 Client 1'; do
    grep -Fq "vault = \"$vault\"" "$XDG_CONFIG_HOME/1Password/ssh/agent.toml"
  done
}

@test "SSH setup: client 2 profile exposes the work vault without replacing SSH config" {
  cd "$TEST_DIR"
  cp "${BATS_TEST_DIRNAME}/../setup-ssh-from-1password.sh" .
  mkdir -p "$HOME/.ssh/config.d" "$HOME/.config/1Password/ssh"
  printf 'Host custom\n  HostName custom.example\n' > "$HOME/.ssh/config"
  printf 'existing\n' > "$HOME/.ssh/config.d/work-2025-client-2.conf"
  for key in work_2025_client_2_github work_2025_client_2_gitea work_2025_client_2_ado; do
    printf 'existing\n' > "$HOME/.ssh/$key.pub"
  done
  printf '[[ssh-keys]]\nvault = "Private"\n' > "$HOME/.config/1Password/ssh/agent.toml"

  run ./setup-ssh-from-1password.sh --profile work-2025-client-2 --no-input
  [ "$status" -eq 0 ]
  grep -Fq 'vault = "Work 2025 Client 2"' "$HOME/.config/1Password/ssh/agent.toml"
  [ "$(cat "$HOME/.ssh/config")" = $'Host custom\n  HostName custom.example' ]
}

@test "SSH setup does not modify the Stow-managed 1Password agent config" {
  mkdir -p "$TEST_DIR/checkout"
  cd "$TEST_DIR/checkout"
  cp "${BATS_TEST_DIRNAME}/../setup-ssh-from-1password.sh" .
  cp "${BATS_TEST_DIRNAME}/../stow.sh" .
  mkdir -p "$TEST_DIR/checkout/1password/.config/1Password/ssh" "$HOME/.config/1Password/ssh" "$HOME/.ssh/config.d"
  cp "${BATS_TEST_DIRNAME}/../1password/.config/1Password/ssh/agent.toml" "$TEST_DIR/checkout/1password/.config/1Password/ssh/agent.toml"
  cp "$TEST_DIR/checkout/1password/.config/1Password/ssh/agent.toml" "$TEST_DIR/original-agent.toml"
  ln -s "$TEST_DIR/checkout/1password/.config/1Password/ssh/agent.toml" "$HOME/.config/1Password/ssh/agent.toml"
  printf 'existing\n' > "$HOME/.ssh/config"
  printf 'existing\n' > "$HOME/.ssh/config.d/work-2025-client-2.conf"
  for key in work_2025_client_2_github work_2025_client_2_gitea work_2025_client_2_ado; do
    printf 'existing\n' > "$HOME/.ssh/$key.pub"
  done
  run ./setup-ssh-from-1password.sh --profile work-2025-client-2 --no-input
  [ "$status" -eq 0 ]
  [[ "$output" == *"Stow-managed 1Password agent config includes vault"* ]]
  cmp "$TEST_DIR/original-agent.toml" "$HOME/.config/1Password/ssh/agent.toml"
}

@test "SSH setup: dry-run shows available items" {
  cd "$TEST_DIR"
  cp "${BATS_TEST_DIRNAME}/../setup-ssh-from-1password.sh" .

  run ./setup-ssh-from-1password.sh --profile personal --dry-run

  [ "$status" -eq 0 ]
  [[ "$output" == *"SSH Config Dry Run"* ]]
  [[ "$output" == *"1Password is not contacted"* ]]
  [[ "$output" == *"SSH base config"* ]]
  [[ "$output" == *"~/.ssh/config.d/personal.conf"* ]]
  [[ "$output" == *"personal_github_authentication"* ]]
  [[ "$output" == *"No files were modified"* ]]
}

@test "SSH setup: safe mode downloads only public keys" {
  cd "$TEST_DIR"
  cp "${BATS_TEST_DIRNAME}/../setup-ssh-from-1password.sh" .

  # Create mock that tracks what fields are requested
  cat > "$MOCK_BIN_DIR/op" <<'EOF'
#!/bin/bash
echo "$@" >> "$TEST_DIR/op-calls.log"

if [[ "$1" == "account" ]] && [[ "$2" == "list" ]]; then
  echo "Account ID: test-account"
  exit 0
fi

if [[ "$1" == "item" ]] && [[ "$2" == "get" ]]; then
  if [[ "$3" == "~/.ssh/config" ]] && [[ "$@" == *"--fields notes"* ]]; then
    jq -n '{value: "Host *\n  IdentityAgent ~/.1password/agent.sock\nInclude ~/.ssh/config.d/*.conf\nInclude ~/.ssh/config.d/*/*.conf\n"}'
    exit 0
  fi

  if [[ "$3" == "~/.ssh/config.d/personal.conf" ]] && [[ "$@" == *"--fields notes"* ]]; then
    jq -n '{value: "Host github.com\n  HostName github.com\n  User git\n  IdentityFile ~/.ssh/personal_github_authentication.pub\n  IdentitiesOnly yes\n"}'
    exit 0
  fi

  if [[ "$@" == *"--fields public key"* ]]; then
    jq -n '{value: "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIN... test@example.com\n"}'
    exit 0
  fi

  if [[ "$@" == *"--fields private key"* ]]; then
    echo "ERROR: Should not request private key in safe mode!" >&2
    exit 1
  fi
fi
exit 1
EOF
  chmod +x "$MOCK_BIN_DIR/op"

  # Run in safe mode (default)
  run ./setup-ssh-from-1password.sh --profile personal

  # Check that only public keys were requested
  grep -q "public key" "$TEST_DIR/op-calls.log"
  run grep -q "private key" "$TEST_DIR/op-calls.log"
  [ "$status" -ne 0 ]
  [ -f "$HOME/.ssh/config.d/personal.conf" ]
  run grep -q "Host github.com" "$HOME/.ssh/config.d/personal.conf"
  [ "$status" -eq 0 ]
}

@test "SSH setup: unsafe mode requires confirmation" {
  skip "Interactive test - requires manual testing"
  cd "$TEST_DIR"
  cp "${BATS_TEST_DIRNAME}/../setup-ssh-from-1password.sh" .

  # Simulate user declining
  run bash -c 'echo "no" | ./setup-ssh-from-1password.sh --profile personal --unsafe'

  [ "$status" -eq 0 ]
  [[ "$output" == *"PRIVATE KEY DOWNLOAD MODE"* ]]
  [[ "$output" == *"Do you want to download private keys?"* ]]
  [[ "$output" == *"Cancelled. Running in safe mode"* ]]
}

@test "SSH setup: unsafe mode with confirmation downloads private keys" {
  cd "$TEST_DIR"
  cp "${BATS_TEST_DIRNAME}/../setup-ssh-from-1password.sh" .

  # Mock sleep to avoid waiting
  cat > "$MOCK_BIN_DIR/sleep" <<'EOF'
#!/bin/bash
exit 0
EOF
  chmod +x "$MOCK_BIN_DIR/sleep"

  # Create mock that allows private key download
  cat > "$MOCK_BIN_DIR/op" <<'EOF'
#!/bin/bash
echo "$@" >> "$TEST_DIR/op-calls.log"

if [[ "$1" == "account" ]] && [[ "$2" == "list" ]]; then
  echo "Account ID: test-account"
  exit 0
fi

if [[ "$1" == "item" ]] && [[ "$2" == "get" ]]; then
  if [[ "$@" == *"--fields private key"* ]]; then
    jq -n '{value: "-----BEGIN OPENSSH PRIVATE KEY-----\nmock private key content\n-----END OPENSSH PRIVATE KEY-----\n"}'
    exit 0
  fi

  if [[ "$@" == *"--fields public key"* ]]; then
    jq -n '{value: "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIN... test@example.com\n"}'
    exit 0
  fi
fi
exit 0
EOF
  chmod +x "$MOCK_BIN_DIR/op"

  run ./setup-ssh-from-1password.sh --profile personal --unsafe --yes --no-input

  # Check that private keys were requested
  grep -q "private key" "$TEST_DIR/op-calls.log"
}

@test "SSH setup: unsafe private key file is restricted while op writes" {
  cd "$TEST_DIR"
  cp "${BATS_TEST_DIRNAME}/../setup-ssh-from-1password.sh" .

  umask 022
  printf 'previous private key\n' > "$HOME/.ssh/personal_github_authentication"
  chmod 644 "$HOME/.ssh/personal_github_authentication"

  cat > "$MOCK_BIN_DIR/sleep" <<'EOF'
#!/bin/bash
exit 0
EOF
  chmod +x "$MOCK_BIN_DIR/sleep"

  cat > "$MOCK_BIN_DIR/op" <<'EOF'
#!/bin/bash
echo "$@" >> "$TEST_DIR/op-calls.log"

file_mode() {
  if stat -c %a "$1" >/dev/null 2>&1; then
    stat -c %a "$1"
  else
    stat -f %Lp "$1"
  fi
}

field_name=""
previous=""
for arg in "$@"; do
  if [[ "$previous" == "--fields" ]]; then
    field_name="$arg"
    break
  fi
  previous="$arg"
done

if [[ "$1" == "account" ]] && [[ "$2" == "list" ]]; then
  echo "Account ID: test-account"
  exit 0
fi

if [[ "$1" == "item" ]] && [[ "$2" == "get" ]]; then
  item_name="$3"

  if [[ "$item_name" == "~/.ssh/config" && ( "$field_name" == "notesPlain" || "$field_name" == "notes" ) ]]; then
    jq -n '{value: "Host *\n  IdentityAgent ~/.1password/agent.sock\nInclude ~/.ssh/config.d/*.conf\nInclude ~/.ssh/config.d/*/*.conf\n"}'
    exit 0
  fi

  if [[ "$item_name" == "~/.ssh/config.d/personal.conf" && ( "$field_name" == "notesPlain" || "$field_name" == "notes" ) ]]; then
    jq -n '{value: "Host github.com\n  HostName github.com\n  User git\n  IdentityFile ~/.ssh/personal_github_authentication.pub\n  IdentitiesOnly yes\n"}'
    exit 0
  fi

  if [[ "$field_name" == "private key" ]]; then
    for staged in "$HOME/.ssh/$item_name".download.*; do
      file_mode "$staged" >> "$TEST_DIR/private-key-open-modes.log"
    done
    jq -n '{value: "-----BEGIN OPENSSH PRIVATE KEY-----\nmock private key content\n-----END OPENSSH PRIVATE KEY-----\n"}'
    exit 0
  fi

  if [[ "$field_name" == "public key" ]]; then
    jq -n '{value: "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIN... test@example.com\n"}'
    exit 0
  fi
fi

echo "Unhandled op command: $@" >&2
exit 1
EOF
  chmod +x "$MOCK_BIN_DIR/op"

  run ./setup-ssh-from-1password.sh --profile personal --unsafe --yes --no-input --force

  [ "$status" -eq 0 ]
  [ -f "$TEST_DIR/private-key-open-modes.log" ]
  run grep -qx "600" "$TEST_DIR/private-key-open-modes.log"
  [ "$status" -eq 0 ]
  if stat -c %a "$HOME/.ssh/personal_github_authentication" >/dev/null 2>&1; then
    mode=$(stat -c %a "$HOME/.ssh/personal_github_authentication")
  else
    mode=$(stat -f %Lp "$HOME/.ssh/personal_github_authentication")
  fi
  [ "$mode" = 600 ]
}

@test "SSH setup: help option shows usage" {
  cd "$TEST_DIR"
  cp "${BATS_TEST_DIRNAME}/../setup-ssh-from-1password.sh" .

  run ./setup-ssh-from-1password.sh --help

  [ "$status" -eq 0 ]
  [[ "$output" == *"Usage:"* ]]
  [[ "$output" == *"--dry-run"* ]]
  [[ "$output" == *"--unsafe"* ]]
  [[ "$output" == *"--no-input"* ]]
  [[ "$output" == *"--yes"* ]]
  [[ "$output" == *"Default behavior:"* ]]
  [[ "$output" == *"public keys only"* ]]
  [[ "$output" == *"Examples:"* ]]
}

@test "SSH setup: non-interactive mode requires an explicit profile" {
  cd "$TEST_DIR"
  cp "${BATS_TEST_DIRNAME}/../setup-ssh-from-1password.sh" .

  run ./setup-ssh-from-1password.sh --dry-run --no-input

  [ "$status" -eq 1 ]
  [[ "$output" == *"No machine profile specified."* ]]
  [[ "$output" == *"--profile"* ]]
}

@test "SSH setup: unsafe non-interactive mode requires --yes" {
  cd "$TEST_DIR"
  cp "${BATS_TEST_DIRNAME}/../setup-ssh-from-1password.sh" .

  run ./setup-ssh-from-1password.sh --profile personal --unsafe --no-input

  [ "$status" -eq 1 ]
  [[ "$output" == *"Unsafe mode requires --yes when --no-input is enabled"* ]]
}

@test "SSH setup: detects missing op command" {
  cd "$TEST_DIR"
  cp "${BATS_TEST_DIRNAME}/../setup-ssh-from-1password.sh" .

  # Remove op from PATH completely, even on hosts where it's genuinely
  # installed system-wide (e.g. Arch's 1password-cli package puts it in
  # /usr/bin, so PATH="/usr/bin:/bin" alone would not exclude it there).
  local isolated_path
  isolated_path="$(path_excluding op)"
  export PATH="$isolated_path"

  run ./setup-ssh-from-1password.sh --profile personal --no-input

  [ "$status" -eq 1 ]
  [[ "$output" == *"1Password CLI (op) is not installed"* ]]
  [[ "$output" == *"brew install --cask 1password-cli"* ]]
}

@test "SSH setup: dry-run never invokes 1Password CLI" {
  cd "$TEST_DIR"
  cp "${BATS_TEST_DIRNAME}/../setup-ssh-from-1password.sh" .
  cat > "$MOCK_BIN_DIR/op" <<'EOF'
#!/bin/bash
printf 'called\n' >> "$TEST_DIR/op-calls.log"
exit 1
EOF
  chmod +x "$MOCK_BIN_DIR/op"

  run ./setup-ssh-from-1password.sh --profile personal --dry-run --no-input
  [ "$status" -eq 0 ]
  [[ "$output" == *"1Password is not contacted"* ]]
  [ ! -e "$TEST_DIR/op-calls.log" ]
  [ ! -e "$HOME/.config/1Password/ssh/agent.toml" ]
}

@test "SSH setup: non-interactive run does not attempt sign-in on CLI failure" {
  cd "$TEST_DIR"
  cp "${BATS_TEST_DIRNAME}/../setup-ssh-from-1password.sh" .
  cat > "$MOCK_BIN_DIR/op" <<'EOF'
#!/bin/bash
printf '%s\n' "$*" >> "$TEST_DIR/op-calls.log"
exit 1
EOF
  chmod +x "$MOCK_BIN_DIR/op"
  run ./setup-ssh-from-1password.sh --profile personal --no-input
  [ "$status" -eq 1 ]
  [[ "$output" == *"1Password CLI is unavailable or not signed in"* ]]
  [ "$(cat "$TEST_DIR/op-calls.log")" = "account list" ]
  [ ! -e "$HOME/.config/1Password/ssh/agent.toml" ]
}

@test "SSH setup: checks for SSH agent socket in dry-run" {
  skip "Cannot create real socket in test environment - tested manually"

  # This test is skipped because we cannot create a real Unix socket
  # in the test environment. The mkfifo creates a named pipe, not a socket.
  # The script uses [ -S ... ] which specifically checks for sockets.
  # This functionality has been tested manually with a real 1Password setup.
}

@test "SSH setup: detects missing SSH agent socket" {
  cd "$TEST_DIR"
  cp "${BATS_TEST_DIRNAME}/../setup-ssh-from-1password.sh" .

  # Ensure socket doesn't exist
  rm -rf "$HOME/.1password"

  run ./setup-ssh-from-1password.sh --profile personal --dry-run

  [ "$status" -eq 0 ]
  [[ "$output" == *"1Password SSH agent socket not found"* ]]
  [[ "$output" == *"Enable it in 1Password Settings"* ]]
}

# Tests for setup-gitconfig-from-1password.sh

@test "Git config setup: dry-run shows available items" {
  cd "$TEST_DIR"
  cp "${BATS_TEST_DIRNAME}/../setup-gitconfig-from-1password.sh" .

  run ./setup-gitconfig-from-1password.sh --dry-run

  [ "$status" -eq 0 ]
  [[ "$output" == *"Git Config Dry Run"* ]]
  [[ "$output" == *"Found in 1Password:"* ]]
  [[ "$output" == *"work .gitconfig_include"* ]]
  [[ "$output" == *"No files were modified"* ]]
}

@test "Git config setup: help option shows usage" {
  cd "$TEST_DIR"
  cp "${BATS_TEST_DIRNAME}/../setup-gitconfig-from-1password.sh" .

  run ./setup-gitconfig-from-1password.sh --help

  [ "$status" -eq 0 ]
  [[ "$output" == *"Usage:"* ]]
  [[ "$output" == *"--dry-run"* ]]
  [[ "$output" == *"Examples:"* ]]
}

@test "Git config setup: detects includeIf directive" {
  cd "$TEST_DIR"
  cp "${BATS_TEST_DIRNAME}/../setup-gitconfig-from-1password.sh" .

  run ./setup-gitconfig-from-1password.sh --dry-run

  [ "$status" -eq 0 ]
  [[ "$output" == *"Found includeIf directive in .gitconfig"* ]]
}

@test "Git config setup: detects missing includeIf" {
  cd "$TEST_DIR"
  cp "${BATS_TEST_DIRNAME}/../setup-gitconfig-from-1password.sh" .

  # Create gitconfig without includeIf
  cat > "$HOME/.gitconfig" <<'EOF'
[user]
  name = Test User
  email = test@example.com
EOF

  run ./setup-gitconfig-from-1password.sh --dry-run

  [ "$status" -eq 0 ]
  [[ "$output" == *"includeIf directive not found"* ]]
  [[ "$output" == *"Will need to add includeIf section"* ]]
}

@test "Git config setup: handles missing gitconfig file" {
  cd "$TEST_DIR"
  cp "${BATS_TEST_DIRNAME}/../setup-gitconfig-from-1password.sh" .

  rm -f "$HOME/.gitconfig"

  run ./setup-gitconfig-from-1password.sh --dry-run

  [ "$status" -eq 0 ]
  [[ "$output" == *"Main .gitconfig not found"* ]]
}

@test "Git config setup: handles unknown options" {
  cd "$TEST_DIR"
  cp "${BATS_TEST_DIRNAME}/../setup-gitconfig-from-1password.sh" .

  run ./setup-gitconfig-from-1password.sh --unknown-option

  [ "$status" -eq 1 ]
  [[ "$output" == *"Unknown option: --unknown-option"* ]]
}

@test "SSH setup: handles unknown options" {
  cd "$TEST_DIR"
  cp "${BATS_TEST_DIRNAME}/../setup-ssh-from-1password.sh" .

  run ./setup-ssh-from-1password.sh --unknown-option

  [ "$status" -eq 1 ]
  [[ "$output" == *"Unknown option: --unknown-option"* ]]
}

@test "Git config setup: a failed 1Password sign-in stops the run" {
  cd "$TEST_DIR"
  cp "${BATS_TEST_DIRNAME}/../setup-gitconfig-from-1password.sh" .
  # shellcheck disable=SC2016 # The mock expands these when it runs.
  printf '%s\n' '#!/bin/bash' 'echo "op $*" >> "$TEST_DIR/op.calls"' 'exit 1' > "$MOCK_BIN_DIR/op"
  chmod +x "$MOCK_BIN_DIR/op"

  run ./setup-gitconfig-from-1password.sh

  [ "$status" -eq 1 ]
  [[ "$output" == *"Failed to sign in to 1Password"* ]]
  if grep -q 'item get' "$TEST_DIR/op.calls"; then return 1; fi
  [ ! -d "$HOME/Developer/work/backups" ]
}
