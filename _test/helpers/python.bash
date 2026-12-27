#!/usr/bin/env bash
# Shared python3 setup for suites that replace HOME.

# A version-manager shim (mise, pyenv) can refuse to run once HOME is replaced.
# Resolve the interpreter it selects now and put that one command, and nothing
# else from its directory, at the front of PATH. Without a working python3 this
# changes nothing, so only the tests that need Python fail.
pin_python3() { # <new-directory-for-the-wrapper>
  local bin_dir="$1" interpreter

  interpreter="$(python3 -c 'import sys; print(sys.executable)' 2>/dev/null)" || return 0
  [[ -x "$interpreter" ]] || return 0
  mkdir -p "$bin_dir"
  printf '#!/usr/bin/env bash\nexec %q "$@"\n' "$interpreter" > "$bin_dir/python3"
  chmod +x "$bin_dir/python3"
  export PATH="$bin_dir:$PATH"
}
