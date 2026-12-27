#!/usr/bin/env bats
# install-slicer-mac.sh installs only files that match the pinned checksums, and never runs a download as root.

setup() {
  # shellcheck disable=SC2046 # one variable name per word
  unset $(git rev-parse --local-env-vars)
  REPO_ROOT="$(git -C "$BATS_TEST_DIRNAME" rev-parse --show-toplevel)"
  T="$BATS_TEST_TMPDIR"
  mkdir -p "$T/bin" "$T/home" "$T/tmp" "$T/blobs" "$T/root" "$T/src"

  # Archives like the vendor's, and a copy of the script that pins them.
  echo '#!/bin/sh' >"$T/src/slicer"
  echo 'openapi: 3.0.0' >"$T/src/openapi.yaml"
  tar -czf "$T/slicer.tgz" -C "$T/src" slicer
  tar -czf "$T/openapi.tgz" -C "$T/src" openapi.yaml
  SLICER_SHA="$(shasum -a 256 "$T/slicer.tgz" | cut -d' ' -f1)"
  OPENAPI_SHA="$(shasum -a 256 "$T/openapi.tgz" | cut -d' ' -f1)"
  cp "$T/slicer.tgz" "$T/blobs/$SLICER_SHA"
  cp "$T/openapi.tgz" "$T/blobs/$OPENAPI_SHA"
  pin "$SLICER_SHA" "$OPENAPI_SHA"

  # curl serves $T/blobs by checksum and, like the real one, only treats an HTTP error as one with -f.
  cat >"$T/bin/curl" <<MOCK
#!/usr/bin/env bash
echo "curl \$*" >>"$T/calls"
fail=false out=/dev/stdout url=""
while [[ \$# -gt 0 ]]; do
  case "\$1" in
    -o) out="\$2"; shift ;;
    -H) [[ "\$2" == "Authorization: Bearer fake-token" ]] || exit 22; shift ;;
    --fail | -*f*) fail=true ;;
    http*) url="\$1" ;;
  esac
  shift
done
case "\$url" in
  "https://ghcr.io/token?scope=repository:openfaasltd/slicer:pull") cat "$T/token" ;;
  https://ghcr.io/v2/openfaasltd/slicer/blobs/sha256:*)
    blob="$T/blobs/\${url##*:}"
    if [[ -e "\$blob" ]]; then cat "\$blob" >"\$out"; elif \$fail; then exit 22; else echo 'not found' >"\$out"; fi
    [[ ! -e "$T/cut-off" ]] || exit 18
    ;;
  *) exit 6 ;;
esac
MOCK
  echo '{"token":"fake-token","expires_in":300}' >"$T/token"
  # sudo writes under $T/root instead of /usr/local, and only ever copies files.
  cat >"$T/bin/sudo" <<MOCK
#!/usr/bin/env bash
echo "sudo \$*" >>"$T/calls"
[[ "\$1" == install ]] || exit 1
exec "\${@/#\/usr\/local/$T/root}"
MOCK
  local tool
  for tool in slicer slicer-mac; do
    printf '%s\n' '#!/bin/sh' "echo \"$tool \$*\" >>\"$T/calls\"; exit 1" >"$T/bin/$tool"
  done
  printf '%s\n' '#!/bin/sh' "cat '$T/arch'" >"$T/bin/uname"
  echo arm64 >"$T/arch"
  chmod +x "$T/bin/"*
}

pin() { # sha256 of the slicer archive, sha256 of the openapi.yaml archive
  sed -E -e "s/^(SLICER_SHA256_(ARM64|X86_64))=.*/\1=\"$1\"/" -e "s/^SPEC_SHA256=.*/SPEC_SHA256=\"$2\"/" \
    "$REPO_ROOT/slicer-mac/install-slicer-mac.sh" >"$T/install.sh"
}

install_slicer() {
  : >"$T/calls"
  run env HOME="$T/home" TMPDIR="$T/tmp" PATH="$T/bin:$PATH" bash "$T/install.sh" --execute --force
}

refused_with() {
  [ "$status" -ne 0 ] || { echo "it did not stop: $output"; return 1; }
  [[ "$output" == *"$1"*"nothing was installed."* ]] || { echo "$output"; return 1; }
  # Nothing after the download ran, and no file is left behind.
  ! grep -qE '^(sudo|slicer)' "$T/calls" || { cat "$T/calls"; return 1; }
  [ -z "$(ls -A "$T/root")" ]
  [ -z "$(ls -A "$T/tmp")" ]
}

@test "slicer install: the pinned files are copied into place and the download is removed" {
  local arch
  for arch in arm64 x86_64; do
    echo "$arch" >"$T/arch"
    install_slicer
    cmp "$T/src/slicer" "$T/root/bin/slicer"
    cmp "$T/src/openapi.yaml" "$T/root/bin/openapi.yaml"
    [ -x "$T/root/bin/slicer" ]
    [ ! -x "$T/root/bin/openapi.yaml" ]
    [ -z "$(ls -A "$T/tmp")" ]
    # Root only ran install(1); the next step after that is the version check.
    [ "$(grep '^sudo' "$T/calls" | cut -d' ' -f1-2 | sort -u)" = "sudo install" ]
    [ "$(grep -v '^sudo\|^curl' "$T/calls")" = "slicer version" ]
  done
}

@test "slicer install: a file that does not match its checksum is refused" {
  cp "$T/openapi.tgz" "$T/blobs/$SLICER_SHA"
  install_slicer
  refused_with "slicer does not match its pinned sha256"

  cp "$T/slicer.tgz" "$T/blobs/$SLICER_SHA"
  : >"$T/blobs/$OPENAPI_SHA"
  install_slicer
  refused_with "openapi.yaml does not match its pinned sha256"
}

@test "slicer install: an empty or malformed pin is refused, not skipped" {
  local bad
  for bad in "" "0" "${SLICER_SHA}0" "$(printf '%064d' 0)"; do
    cp "$T/slicer.tgz" "$T/blobs/${bad:-empty}"
    cp "$T/slicer.tgz" "$T/blobs/sha256"
    pin "$bad" "$OPENAPI_SHA"
    install_slicer
    refused_with ""
  done
}

@test "slicer install: a failed or cut-off download is refused" {
  touch "$T/cut-off"
  install_slicer
  refused_with "could not download slicer"
}

@test "slicer install: a missing release is refused" {
  pin "$(printf '%064d' 1)" "$OPENAPI_SHA"
  install_slicer
  refused_with "could not download slicer"
}

@test "slicer install: no token is refused" {
  local answer
  for answer in '' '{}' '{"token":""}' 'not found'; do
    echo "$answer" >"$T/token"
    install_slicer
    refused_with "could not reach the slicer download registry"
  done
}

@test "slicer install: an archive without the file, or with a link in its place, is refused" {
  local sha
  ln -sf /etc/hosts "$T/src/slicer"
  tar -czf "$T/link.tgz" -C "$T/src" slicer
  for archive in "$T/openapi.tgz" "$T/link.tgz"; do
    sha="$(shasum -a 256 "$archive" | cut -d' ' -f1)"
    cp "$archive" "$T/blobs/$sha"
    pin "$sha" "$OPENAPI_SHA"
    install_slicer
    refused_with "could not unpack slicer"
  done
}

@test "slicer install: an unknown processor is refused before any download" {
  echo riscv64 >"$T/arch"
  install_slicer
  refused_with "no pinned slicer build for riscv64"
  [ ! -s "$T/calls" ]
}

@test "slicer install: the script pins a version and three sha256 checksums, and pipes no download to a shell" {
  local script="$REPO_ROOT/slicer-mac/install-slicer-mac.sh"
  grep -qE '^SLICER_VERSION="[0-9]+\.[0-9]+\.[0-9]+"$' "$script"
  [ "$(grep -cE '^(SLICER_SHA256_ARM64|SLICER_SHA256_X86_64|SPEC_SHA256)="[0-9a-f]{64}"$' "$script")" -eq 3 ]
  run grep -nE 'sudo (ba|z)?sh|\| *(sudo )?(ba|z)?sh( |$)' "$script" "$REPO_ROOT/slicer-mac/README.md"
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
}
