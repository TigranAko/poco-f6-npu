#!/data/data/com.termux/files/usr/bin/bash
# tests/test_thermal_guard.sh — проверяет scripts/thermal_guard.sh с заглушками.
set -u

# shellcheck source=/dev/null
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

GUARD="$REPO_DIR/scripts/thermal_guard.sh"
tmp="$(make_temp_dir)"
stub="$tmp/bin"
mkdir -p "$stub"

battery="$tmp/battery.temp"
alive="$tmp/server_alive"
pkilllog="$tmp/pkill.log"
guardlog="$tmp/guard.log"
pidfile="$tmp/guard.pid"
printf '41\n' >"$battery"
: >"$alive"

cat >"$stub/termux-battery-status" <<'EOF'
#!/bin/sh
val="$(cat "$BATTERY_FILE")"
printf '{"temperature": %s}\n' "$val"
EOF

cat >"$stub/pgrep" <<'EOF'
#!/bin/sh
if [ -f "$SERVER_ALIVE" ]; then
    exit 0
fi
exit 1
EOF

cat >"$stub/pkill" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >> "$PKILL_LOG"
exit 0
EOF
chmod +x "$stub/termux-battery-status" "$stub/pgrep" "$stub/pkill"

GUARD_PID=""
cleanup_test() {
    if [ -n "$GUARD_PID" ] && kill -0 "$GUARD_PID" 2>/dev/null; then
        kill "$GUARD_PID" 2>/dev/null || true
        wait "$GUARD_PID" 2>/dev/null || true
    fi
    cleanup_tmp_dirs
}
trap cleanup_test EXIT

wait_for_file() {
    local file="$1" needle="$2" i=0
    while [ "$i" -lt 50 ]; do
        if [ -f "$file" ] && grep -Fq -- "$needle" "$file" 2>/dev/null; then
            return 0
        fi
        sleep 0.1
        i=$((i + 1))
    done
    return 1
}

env -u NPU_HOME -u NPU_ENV_FILE -u NPU_BATTERY_MAX -u NPU_BATTERY_RESUME \
    -u NPU_GUARD_INTERVAL -u NPU_GUARD_LOG -u NPU_GUARD_PIDFILE \
    NPU_HOME="$tmp/home" \
    NPU_ENV_FILE="$tmp/no.env" \
    NPU_BATTERY_MAX=40 \
    NPU_BATTERY_RESUME=38.5 \
    NPU_GUARD_INTERVAL=0.1 \
    NPU_GUARD_LOG="$guardlog" \
    NPU_GUARD_PIDFILE="$pidfile" \
    BATTERY_FILE="$battery" \
    SERVER_ALIVE="$alive" \
    PKILL_LOG="$pkilllog" \
    PATH="$stub:$PATH" \
    bash "$GUARD" >"$tmp/guard.out" 2>&1 &
GUARD_PID=$!

# high temperature -> pause
if wait_for_file "$guardlog" "paused"; then
    pass "guard logs paused at high temperature"
else
    fail "guard logs paused at high temperature (log: $(cat "$guardlog" 2>/dev/null || true))"
fi
if wait_for_file "$pkilllog" "-STOP -x llama-server"; then
    pass "guard sends SIGSTOP via pkill"
else
    fail "guard sends SIGSTOP via pkill (log: $(cat "$pkilllog" 2>/dev/null || true))"
fi
assert_file_exists "$pidfile" "pidfile exists while guard runs"

# cooling down -> resume
printf '37.5\n' >"$battery"
if wait_for_file "$guardlog" "resumed"; then
    pass "guard logs resumed after cooldown"
else
    fail "guard logs resumed after cooldown (log: $(cat "$guardlog" 2>/dev/null || true))"
fi
if wait_for_file "$pkilllog" "-CONT -x llama-server"; then
    pass "guard sends SIGCONT via pkill"
else
    fail "guard sends SIGCONT via pkill (log: $(cat "$pkilllog" 2>/dev/null || true))"
fi

# server disappears -> guard exits and removes pidfile
rm -f "$alive"
i=0
while kill -0 "$GUARD_PID" 2>/dev/null && [ "$i" -lt 50 ]; do
    sleep 0.1
    i=$((i + 1))
done
if kill -0 "$GUARD_PID" 2>/dev/null; then
    fail "guard exits after llama-server disappears"
    kill "$GUARD_PID" 2>/dev/null || true
    wait "$GUARD_PID" 2>/dev/null || true
    GUARD_PID=""
else
    pass "guard exits after llama-server disappears"
    wait "$GUARD_PID" 2>/dev/null
    guard_rc=$?
    GUARD_PID=""
    assert_eq "0" "$guard_rc" "guard exits with status 0"
fi

log_text="$(cat "$guardlog" 2>/dev/null || true)"
assert_contains "$log_text" "guard stops" "guard log mentions guard stops"
assert_file_missing "$pidfile" "pidfile removed on exit"

finish_tests
