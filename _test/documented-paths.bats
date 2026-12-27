#!/usr/bin/env bats
# Every script that a tracked Markdown file or Brewfile names must exist.

setup() {
  # shellcheck disable=SC2046 # one variable name per word
  unset $(git rev-parse --local-env-vars)
  REPO_ROOT="$(git -C "$BATS_TEST_DIRNAME" rev-parse --show-toplevel)"
  CHECK="$BATS_TEST_DIRNAME/helpers/documented_paths.py"
}

@test "documented paths: every script named in the docs and Brewfiles exists" {
  run python3 "$CHECK" "$REPO_ROOT"
  [ "$status" -eq 0 ] || { printf '%s\n' "$output"; return 1; }
}

@test "documented paths: a missing script is reported and a present one is not" {
  local repo="$BATS_TEST_TMPDIR/repo"
  mkdir -p "$repo/docs" "$repo/scripts"
  git -C "$repo" init -q
  touch "$repo/scripts/here.sh" "$repo/docs/near.sh"
  printf '%s\n' '# use ./gone.sh instead.' >"$repo/Brewfile.posix"
  # shellcheck disable=SC2016 # the backticks and $HOME are Markdown text
  printf '%s\n' 'Run `./scripts/here.sh`, [near](near.sh), here.sh, ~/other.sh, /abs/x.sh and <temp-dir>/y.sh.' \
    'Then `scripts/moved.sh --execute`, ../lost.py, old.bats and $HOME/z.sh.' >"$repo/docs/a.md"
  git -C "$repo" add .
  run python3 "$CHECK" "$repo"
  [ "$status" -eq 1 ]
  [ "$output" = $'Brewfile.posix:1: ./gone.sh does not exist\ndocs/a.md:2: scripts/moved.sh does not exist\ndocs/a.md:2: ../lost.py does not exist\ndocs/a.md:2: old.bats does not exist' ]
}
