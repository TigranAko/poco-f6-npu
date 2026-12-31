#!/data/data/com.termux/files/usr/bin/bash
# tests/lib.sh — общие помощники для bash-тестов.
# Подключается из tests/test_*.sh:  . "$(dirname "$0")/lib.sh"
# Тесты запускаются через `bash tests/run.sh` (shebang Termux в CI не используется).

set -u

REPO_DIR="${REPO_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
TEST_COUNT=0
TEST_FAILURES=0
TEST_TMP_DIRS=()

_tmp_base() {
    if [ -n "${TMPDIR:-}" ] && [ -d "$TMPDIR" ] && [ -w "$TMPDIR" ]; then
        printf '%s' "$TMPDIR"
    elif [ -n "${PREFIX:-}" ] && [ -d "$PREFIX/tmp" ] && [ -w "$PREFIX/tmp" ]; then
        printf '%s' "$PREFIX/tmp"
    else
        mkdir -p "$HOME/.cache"
        printf '%s' "$HOME/.cache"
    fi
}

make_temp_dir() {
    local base dir
    base="$(_tmp_base)"
    mkdir -p "$base"
    dir="$(mktemp -d "$base/poco-f6-npu-test.XXXXXX")" || return 1
    TEST_TMP_DIRS+=("$dir")
    printf '%s\n' "$dir"
}

cleanup_tmp_dirs() {
    local d
    if [ "${#TEST_TMP_DIRS[@]}" -gt 0 ]; then
        for d in "${TEST_TMP_DIRS[@]}"; do
            [ -n "$d" ] && [ -d "$d" ] && rm -rf "$d"
        done
    fi
    TEST_TMP_DIRS=()
}
trap cleanup_tmp_dirs EXIT

pass() {
    TEST_COUNT=$((TEST_COUNT + 1))
    printf '  ok   %s\n' "$*"
}

fail() {
    TEST_COUNT=$((TEST_COUNT + 1))
    TEST_FAILURES=$((TEST_FAILURES + 1))
    printf '  FAIL %s\n' "$*" >&2
}

assert_eq() {
    local expected="$1" actual="$2" msg="${3:-values differ}"
    if [ "$expected" = "$actual" ]; then
        pass "$msg"
    else
        fail "$msg (expected: '$expected', actual: '$actual')"
    fi
}

assert_ne() {
    local unexpected="$1" actual="$2" msg="${3:-values should differ}"
    if [ "$unexpected" != "$actual" ]; then
        pass "$msg"
    else
        fail "$msg (both: '$actual')"
    fi
}

assert_contains() {
    local haystack="$1" needle="$2" msg="${3:-}"
    [ -n "$msg" ] || msg="contains: $needle"
    case "$haystack" in
        *"$needle"*) pass "$msg" ;;
        *) fail "$msg (missing: '$needle'; got: '$haystack')" ;;
    esac
}

assert_not_contains() {
    local haystack="$1" needle="$2" msg="${3:-}"
    [ -n "$msg" ] || msg="does not contain: $needle"
    case "$haystack" in
        *"$needle"*) fail "$msg (unexpected: '$needle'; got: '$haystack')" ;;
        *) pass "$msg" ;;
    esac
}

assert_file_exists() {
    local path="$1" msg="${2:-file exists: $1}"
    if [ -f "$path" ]; then
        pass "$msg"
    else
        fail "$msg (missing: $path)"
    fi
}

assert_file_missing() {
    local path="$1" msg="${2:-file absent: $1}"
    if [ ! -e "$path" ]; then
        pass "$msg"
    else
        fail "$msg (unexpected: $path)"
    fi
}

# Запускает команду, печатает stdout+stderr и возвращает её код.
# Использование: out="$(run_capture cmd args...)" внутри $(...) теряет код,
# поэтому для проверки кода используйте run_in <var_out> <var_rc> cmd...
run_capture() {
    "$@" 2>&1
}

# run_in OUTVAR RCVAR cmd args...
# Кладёт объединённый вывод в OUTVAR, код возврата — в RCVAR (без subshell).
run_in() {
    local _out_var="$1" _rc_var="$2"
    shift 2
    local _out _rc
    _out="$("$@" 2>&1)"
    _rc=$?
    printf -v "$_out_var" '%s' "$_out"
    printf -v "$_rc_var" '%s' "$_rc"
}

finish_tests() {
    local name="${1:-$(basename "$0")}"
    if [ "$TEST_FAILURES" -eq 0 ]; then
        printf '  -- %s: %d assertions, 0 failures\n' "$name" "$TEST_COUNT"
        exit 0
    else
        printf '  -- %s: %d assertions, %d FAILURES\n' "$name" "$TEST_COUNT" "$TEST_FAILURES" >&2
        exit 1
    fi
}
