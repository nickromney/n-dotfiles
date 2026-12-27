#!/usr/bin/env bats

setup() {
  load helpers/python
  REAL_HOME="$BATS_TEST_TMPDIR/real-home"
  SHIMS="$BATS_TEST_TMPDIR/shims"
  RUNTIME="$BATS_TEST_TMPDIR/run time/bin" # the space checks quoting
  mkdir -p "$REAL_HOME" "$SHIMS" "$RUNTIME"
  cat > "$RUNTIME/python3" <<'EOF'
#!/bin/sh
[ "$1" = -c ] && { echo "$0"; exit 0; }
echo "real: $*"
EOF
  printf '%s\n' '#!/bin/sh' 'exit 0' > "$RUNTIME/neighbour"
  # Like a mise shim: it only works while HOME is the one it was configured for.
  cat > "$SHIMS/python3" <<EOF
#!/bin/sh
[ "\$HOME" = "$REAL_HOME" ] || { echo "config is not trusted" >&2; exit 1; }
exec "$RUNTIME/python3" "\$@"
EOF
  chmod +x "$RUNTIME/"* "$SHIMS/python3"
}

@test "pin_python3: python3 keeps working after HOME is replaced" {
  export HOME="$REAL_HOME" PATH="$SHIMS:/usr/bin:/bin"
  run env HOME="$BATS_TEST_TMPDIR/other" python3 'a b' c
  [ "$status" -eq 1 ] # the shim alone refuses

  pin_python3 "$BATS_TEST_TMPDIR/pinned"
  run env HOME="$BATS_TEST_TMPDIR/other" python3 'a b' c
  [ "$status" -eq 0 ]
  [ "$output" = "real: a b c" ]
}

@test "pin_python3: nothing else from the interpreter's directory reaches PATH" {
  export HOME="$REAL_HOME" PATH="$SHIMS:/usr/bin:/bin"
  pin_python3 "$BATS_TEST_TMPDIR/pinned"
  run command -v neighbour
  [ "$status" -ne 0 ]
  [ "$PATH" = "$BATS_TEST_TMPDIR/pinned:$SHIMS:/usr/bin:/bin" ]
}

@test "pin_python3: a missing or broken python3 leaves PATH alone and setup working" {
  local before
  mkdir -p "$BATS_TEST_TMPDIR/tools"
  ln -s /bin/mkdir "$BATS_TEST_TMPDIR/tools/mkdir"
  before="$PATH"

  export PATH="$BATS_TEST_TMPDIR/tools"
  pin_python3 "$BATS_TEST_TMPDIR/pinned"
  [ "$PATH" = "$BATS_TEST_TMPDIR/tools" ]

  export PATH="$SHIMS:/usr/bin:/bin" # HOME is not the shim's, so the shim fails
  pin_python3 "$BATS_TEST_TMPDIR/pinned"
  [ "$PATH" = "$SHIMS:/usr/bin:/bin" ]
  export PATH="$before"
  [ ! -e "$BATS_TEST_TMPDIR/pinned" ]
}
