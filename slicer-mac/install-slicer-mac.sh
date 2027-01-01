#!/usr/bin/env bash
# Installs the slicer CLI and slicer-mac bundle.
# Defaults to dry-run mode; pass --execute to install.

set -euo pipefail

DRY_RUN=true
FORCE=false
NO_TRAY=false

usage() {
  local exit_code=${1:-0}

  cat <<'EOF'
Usage: slicer-mac/install-slicer-mac.sh [options]

Install the slicer CLI plus the slicer-mac bundle and launchd service.
This script defaults to dry-run mode.

Options:
  -d, --dry-run  Preview the install steps without changing the machine
      --execute  Run the install for real
  -f, --force    With --execute, install over an existing slicer installation
  -h, --help     Show this help message
      --no-tray  Skip the slicer tray service

Examples:
  slicer-mac/install-slicer-mac.sh
  slicer-mac/install-slicer-mac.sh --execute
  slicer-mac/install-slicer-mac.sh --execute --force --no-tray
EOF

  exit "$exit_code"
}

expect_output() {
  local label="$1"
  local expected="$2"
  local output="$3"

  if echo "$output" | grep -qF "$expected"; then
    echo "  ok: $expected"
  else
    echo "ERROR: $label did not produce expected output." >&2
    echo "  expected: $expected" >&2
    exit 1
  fi
}

parse_args() {
  while [[ $# -gt 0 ]]; do
    case $1 in
      --execute)
        DRY_RUN=false
        shift
        ;;
      -d|--dry-run)
        DRY_RUN=true
        shift
        ;;
      -f|--force)
        FORCE=true
        shift
        ;;
      --no-tray)
        NO_TRAY=true
        shift
        ;;
      -h|--help)
        usage 0
        ;;
      *)
        echo "Unknown argument: $1" >&2
        usage 1
        ;;
    esac
  done
}

# The files of one Slicer release, named by their sha256 in the vendor's image
# ghcr.io/openfaasltd/slicer. See "Changing the pinned version" in README.md.
SLICER_VERSION="0.1.251"
SLICER_SHA256_ARM64="cf6179ece13a6abb6845aa73636c663fc15ec5da3398da6e8f0b5d30e98c39de"
SLICER_SHA256_X86_64="1b0903b3e656581c93c47d05edfcba1cbf32537451daef32994551c61f01584f"
SPEC_SHA256="619a4aaab5397398ca9aff9b1f7d127a0e66e0df2fba6916f5784efa4984a3a2"

slicer_sha256() {
  case "$(uname -m)" in
    arm64) echo "$SLICER_SHA256_ARM64" ;;
    x86_64) echo "$SLICER_SHA256_X86_64" ;;
    *)
      echo "Error: no pinned slicer build for $(uname -m); nothing was installed." >&2
      return 1
      ;;
  esac
}

# Download one archive by its sha256, check it, then unpack the one file it should hold.
fetch_pinned() {
  local token="$1" sha256="$2" file="$3" dir="$4"

  if ! curl -fsSL -H "Authorization: Bearer $token" \
    "https://ghcr.io/v2/openfaasltd/slicer/blobs/sha256:$sha256" -o "$dir/$file.tgz"; then
    echo "Error: could not download $file; nothing was installed." >&2
    return 1
  fi
  if ! echo "$sha256  $dir/$file.tgz" | shasum -a 256 -c - >/dev/null 2>&1; then
    echo "Error: $file does not match its pinned sha256; nothing was installed." >&2
    return 1
  fi
  if ! tar -xzf "$dir/$file.tgz" -C "$dir" "$file" || [[ ! -f "$dir/$file" || -L "$dir/$file" ]]; then
    echo "Error: could not unpack $file; nothing was installed." >&2
    return 1
  fi
}

# Into your own folder, so no step needs an administrator.
install_slicer_cli() (
  local sha256 download_dir token
  sha256="$(slicer_sha256)" || exit 1
  download_dir="$(mktemp -d "${TMPDIR:-/tmp}/slicer-install.XXXXXX")"
  trap 'rm -rf "$download_dir"' EXIT

  # The registry gives anyone a short-lived token for public images.
  token="$(curl -fsSL "https://ghcr.io/token?scope=repository:openfaasltd/slicer:pull" \
    | sed -nE 's/.*"token" *: *"([^"]+)".*/\1/p')" || token=""
  if [[ -z "$token" ]]; then
    echo "Error: could not reach the slicer download registry; nothing was installed." >&2
    exit 1
  fi
  fetch_pinned "$token" "$sha256" slicer "$download_dir" || exit 1
  fetch_pinned "$token" "$SPEC_SHA256" openapi.yaml "$download_dir" || exit 1

  install -d -m 0755 "$HOME/.local/bin" || exit 1
  install -m 0755 "$download_dir/slicer" "$HOME/.local/bin/slicer" || exit 1
  install -m 0644 "$download_dir/openapi.yaml" "$HOME/.local/bin/openapi.yaml" || exit 1
)

main() {
  local found_count
  local bundle_output
  local mac_output

  if [[ $EUID -eq 0 ]]; then
    echo "Error: do not run as root. Nothing here needs it." >&2
    exit 1
  fi

  parse_args "$@"

  # Where this script and the vendor's put the CLI before.
  SUDO_PATHS=(
    "/usr/local/bin/slicer"
    "/usr/local/bin/openapi.yaml"
  )

  USER_PATHS=(
    "$HOME/.local/bin/slicer"
    "$HOME/.local/bin/openapi.yaml"
    "$HOME/slicer"
    "$HOME/slicer-mac"
    "$HOME/Library/LaunchAgents/com.openfaasltd.slicer-mac.plist"
    "$HOME/Library/LaunchAgents/com.openfaasltd.slicer-mac.tray.plist"
  )

  found_sudo=()
  found_user=()

  for path in "${SUDO_PATHS[@]}"; do
    [[ -e "$path" ]] || [[ -L "$path" ]] && found_sudo+=("$path") || true
  done

  for path in "${USER_PATHS[@]}"; do
    [[ -e "$path" ]] || [[ -L "$path" ]] && found_user+=("$path") || true
  done

  found_count=$(( ${#found_sudo[@]} + ${#found_user[@]} ))

  if [[ $found_count -gt 0 ]]; then
    echo "Existing slicer artifacts found ($found_count):"
    for path in "${found_sudo[@]+"${found_sudo[@]}"}"; do
      echo "  [sudo] $path"
    done
    for path in "${found_user[@]+"${found_user[@]}"}"; do
      echo "  [user] $path"
    done
    echo ""
    if ! "$FORCE" && ! "$DRY_RUN"; then
      echo "Pass --force to install over existing, or run remove-slicer-mac.sh --execute first." >&2
      exit 1
    fi
  fi

  if "$DRY_RUN"; then
    echo "[dry-run] Would run:"
    echo "  download slicer $SLICER_VERSION from ghcr.io/openfaasltd/slicer and check its sha256"
    echo "  install -m 0755 <temp-dir>/slicer $HOME/.local/bin/slicer"
    echo "  install -m 0644 <temp-dir>/openapi.yaml $HOME/.local/bin/openapi.yaml"
    echo "  slicer version"
    echo "  slicer install slicer-mac $HOME/slicer-mac"
    if "$NO_TRAY"; then
      echo "  slicer-mac install --no-tray"
    else
      echo "  slicer-mac install"
    fi
    echo "  slicer-mac up"
    echo "  slicer vm list"
    echo ""
    if "$FORCE"; then
      echo "[dry-run] --force would install over existing artifacts."
    elif [[ $found_count -gt 0 ]]; then
      echo "[dry-run] Would be blocked by existing artifacts (pass --force to override)."
    fi
    echo ""
    echo "Pass --execute to install, or --execute --force to install over existing."
    exit 0
  fi

  echo "==> Installing slicer CLI $SLICER_VERSION..."
  install_slicer_cli
  export PATH="$HOME/.local/bin:$PATH"
  if [[ ${#found_sudo[@]} -gt 0 ]]; then
    echo "An older copy is still there. To remove it: sudo rm ${found_sudo[*]}"
  fi

  echo ""
  echo "==> Checking slicer version..."
  slicer version

  echo ""
  echo "==> Installing slicer-mac bundle to $HOME/slicer-mac..."
  bundle_output=$(slicer install slicer-mac "$HOME/slicer-mac" 2>&1 | tee /dev/stderr)

  expect_output "slicer install" \
    "Installed slicer-mac bundle to: $HOME/slicer-mac" \
    "$bundle_output"

  cd "$HOME/slicer-mac"
  export PATH="$HOME/slicer-mac:$PATH"

  if "$NO_TRAY"; then
    echo ""
    echo "==> Running slicer-mac install --no-tray..."
    mac_output=$(slicer-mac install --no-tray 2>&1 | tee /dev/stderr)
  else
    echo ""
    echo "==> Running slicer-mac install..."
    mac_output=$(slicer-mac install 2>&1 | tee /dev/stderr)
  fi

  expect_output "slicer-mac install" \
    "[INFO] Installed launchd plist at $HOME/Library/LaunchAgents/com.openfaasltd.slicer-mac.plist" \
    "$mac_output"

  expect_output "slicer-mac install" \
    "[INFO] user service started with launchd label com.openfaasltd.slicer-mac" \
    "$mac_output"

  echo ""
  echo "==> Starting slicer-mac..."
  slicer-mac up

  echo ""
  echo "==> Verifying (slicer vm list)..."
  slicer vm list

  echo ""
  echo "Done."
}

main "$@"
