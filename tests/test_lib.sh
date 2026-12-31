#!/data/data/com.termux/files/usr/bin/bash
# tests/test_lib.sh — самопроверка помощников tests/lib.sh.
set -u

# shellcheck source=/dev/null
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

assert_eq "a" "a" "assert_eq equal values"
assert_ne "a" "b" "assert_ne different values"
assert_contains "hello world" "world" "assert_contains substring"
assert_not_contains "hello world" "planet" "assert_not_contains absent substring"

tmp="$(make_temp_dir)"
if [ -d "$tmp" ]; then
    pass "make_temp_dir creates directory"
else
    fail "make_temp_dir creates directory (missing: $tmp)"
fi
file="$tmp/sample.txt"
printf 'x\n' > "$file"
assert_file_exists "$file" "assert_file_exists detects file"
assert_file_missing "$tmp/missing.txt" "assert_file_missing detects absent file"

out=""
rc=0
run_in out rc bash -c 'printf "line1\nline2\n"; exit 7'
assert_eq "7" "$rc" "run_in captures exit code"
assert_contains "$out" "line1" "run_in captures stdout"
assert_contains "$out" "line2" "run_in captures all output lines"

finish_tests
