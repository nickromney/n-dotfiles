#!/usr/bin/env bash
set -euo pipefail

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Check if bats is installed
if ! command -v bats &> /dev/null; then
    echo -e "${RED}Error: BATS is not installed${NC}"
    echo "Please install BATS:"
    echo "  mise install             # bats is in mise/.config/mise/config.toml"
    echo "  brew install bats-core   # macOS/Homebrew-on-Linux, alternative"
    echo "  sudo pacman -S bats      # Arch/Omarchy, alternative"
    exit 1
fi

# Change to test directory
cd "$(dirname "${BASH_SOURCE[0]}")"

# Run tests
echo -e "${YELLOW}Running ALL BATS tests...${NC}"
echo

# Run all .bats files. Files run concurrently (each test already works in its
# own temporary directory); output is buffered per file and printed in the
# same order as a serial run. TEST_JOBS=1 runs one file at a time and streams.
all_passed=true
results_dir="$(mktemp -d)"
trap 'rm -rf "$results_dir"' EXIT
test_jobs="${TEST_JOBS:-$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 4)}"
if [[ ! "$test_jobs" =~ ^[1-9][0-9]*$ ]]; then
    echo -e "${RED}Error: TEST_JOBS must be a positive integer${NC}" >&2
    exit 1
fi

if [ "$test_jobs" -eq 1 ]; then
    for test_file in *.bats; do
        echo -e "${YELLOW}Running $test_file...${NC}"
        if ! bats --tap "$test_file" 2>&1 | tee "$results_dir/$test_file.out"; then
            all_passed=false
        fi
        echo
    done
else
    # shellcheck disable=SC2016 # $0/$1 belong to the inner shell
    printf '%s\0' *.bats | xargs -0 -n 1 -P "$test_jobs" sh -c \
        'bats --tap "$1" >"$0/$1.out" 2>&1; echo "$?" >"$0/$1.status"' "$results_dir"
    for test_file in *.bats; do
        echo -e "${YELLOW}Running $test_file...${NC}"
        cat "$results_dir/$test_file.out"
        if [ "$(cat "$results_dir/$test_file.status" 2>/dev/null)" != "0" ]; then
            all_passed=false
        fi
        echo
    done
fi

# End with the totals, so that a gate log shows how many tests really ran. A file that
# printed no result did not run any test, whatever its exit status was.
totals="$(cd "$results_dir" && awk '
    /^(not )?ok [0-9]+ / {
        tests++; seen[FILENAME] = 1
        if (/^not /) failed++
        else if (/ # skip( |$)/) skipped++
    }
    END {
        for (i = 1; i < ARGC; i++) if (!(ARGV[i] in seen)) none = none " " substr(ARGV[i], 3, length(ARGV[i]) - 6)
        printf "%d tests in %d files: %d passed, %d failed, %d skipped%s\n", tests, ARGC - 1,
            tests - failed - skipped, failed, skipped, none ? "; no results from" none : ""
    }' ./*.out)"
echo "$totals"
if [[ "$totals" == *"no results from"* ]]; then
    all_passed=false
fi

if [ "$all_passed" = true ]; then
    echo -e "${GREEN}All tests passed!${NC}"
    exit 0
else
    echo -e "${RED}Some tests failed!${NC}"
    exit 1
fi
