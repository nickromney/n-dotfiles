#!/usr/bin/env bats
# run_tests.sh ends with the number of tests, so that a gate log shows how many really ran.

setup() {
  T="$BATS_TEST_TMPDIR/suite"
  mkdir -p "$T"
  cp "$BATS_TEST_DIRNAME/run_tests.sh" "$T/"
  printf '%s\n' '@test "a passes" { true; }' '@test "b is skipped" { skip "why"; }' '@test "c not ok 9 # skipped in name" { true; }' >"$T/one.bats"
  printf '%s\n' '@test "d passes" { true; }' >"$T/two.bats"
}

# The suite under test is a second bats run, which must not see this one's settings.
run_suite() {
  run env -i HOME="$HOME" PATH="$BATS_ROOT/bin:$PATH" TMPDIR="$BATS_TEST_TMPDIR" TERM=xterm "$@" "$T/run_tests.sh"
}

@test "run_tests: prints the totals, run one file at a time or together" {
  local jobs
  for jobs in 1 2; do
    run_suite TEST_JOBS="$jobs"
    [ "$status" -eq 0 ] || { echo "$output"; return 1; }
    [[ "$output" == *"4 tests in 2 files: 3 passed, 0 failed, 1 skipped"* ]] || { echo "$output"; return 1; }
  done
}

@test "run_tests: a failing test, a file that does not load and an empty file all fail the run" {
  local jobs
  for jobs in 1 2; do
    printf '%s\n' '@test "e fails" { false; }' >"$T/three.bats"
    run_suite TEST_JOBS="$jobs"
    [ "$status" -eq 1 ]
    [[ "$output" == *"5 tests in 3 files: 3 passed, 1 failed, 1 skipped"* ]] || { echo "$output"; return 1; }

    printf '%s\n' '# no tests here' >"$T/three.bats"
    run_suite TEST_JOBS="$jobs"
    [ "$status" -eq 1 ]
    [[ "$output" == *"no results from three.bats"* ]] || { echo "$output"; return 1; }

    printf '%s\n' '@test "broken" {' >"$T/three.bats"
    run_suite TEST_JOBS="$jobs"
    [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  done
}
