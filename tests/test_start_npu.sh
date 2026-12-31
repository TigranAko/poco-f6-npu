#!/data/data/com.termux/files/usr/bin/bash
# tests/test_start_npu.sh — тесты scripts/start_npu.sh на изолированном окружении и заглушках.
set -u

# shellcheck source=/dev/null
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"
out=""
rc=0

CLEANUP_PIDS=()

stop_stub_server() {
    local pf="$1" pid
    [ -f "$pf" ] || return 0
    pid="$(cat "$pf" 2>/dev/null || true)"
    if [ -n "$pid" ]; then
        CLEANUP_PIDS+=("$pid")
        kill "$pid" 2>/dev/null || true
        for _ in 1 2 3 4 5 6 7 8 9 10; do
            kill -0 "$pid" 2>/dev/null || break
            sleep 0.1
        done
    fi
    rm -f "$pf"
}

cleanup() {
    local pf p
    for pf in "$PIDFILE" "$GUARD_PIDFILE"; do
        if [ -f "$pf" ]; then
            p="$(cat "$pf" 2>/dev/null || true)"
            [ -n "$p" ] && kill "$p" 2>/dev/null || true
        fi
    done
    if [ "${#CLEANUP_PIDS[@]}" -gt 0 ]; then
        for p in "${CLEANUP_PIDS[@]}"; do
            [ -n "$p" ] && kill "$p" 2>/dev/null || true
        done
    fi
    cleanup_tmp_dirs
}
trap cleanup EXIT

TMP="$(make_temp_dir)" || { echo "не удалось создать temp dir" >&2; exit 1; }

STUB_BIN="$TMP/stub"
mkdir -p "$STUB_BIN"

cat > "$STUB_BIN/curl" <<'STUB'
#!/bin/sh
case " $* " in
    *"/health"*)
        if [ -n "${STUB_HEALTH_FILE:-}" ] && [ -f "$STUB_HEALTH_FILE" ]; then
            exit 0
        fi
        if [ -n "${STUB_HEALTH_PIDFILE:-}" ] && [ -f "$STUB_HEALTH_PIDFILE" ]; then
            if [ -n "${STUB_LLAMA_ARGS:-}" ]; then
                grep -q '^POWER=' "$STUB_LLAMA_ARGS" 2>/dev/null || exit 22
            fi
            exit 0
        fi
        exit "${STUB_CURL_FAIL_RC:-22}"
        ;;
esac
exit "${STUB_CURL_RC:-0}"
STUB

cat > "$STUB_BIN/llama-server" <<'STUB'
#!/bin/sh
if [ -n "${STUB_LLAMA_ARGS:-}" ]; then
    tmp_args="$STUB_LLAMA_ARGS.tmp.$$"
    {
        printf 'ARGS=%s\n' "$*"
        printf 'STUB_MARKER=%s\n' "${STUB_MARKER:-}"
        printf 'POWER=%s\n' "${GGML_HEXAGON_POWER_MODE:-}"
    } > "$tmp_args"
    mv "$tmp_args" "$STUB_LLAMA_ARGS"
fi
exec sleep 30
STUB

cat > "$STUB_BIN/termux-wake-lock" <<'STUB'
#!/bin/sh
exit 0
STUB

cat > "$STUB_BIN/termux-wake-unlock" <<'STUB'
#!/bin/sh
exit 0
STUB

cat > "$STUB_BIN/termux-battery-status" <<'STUB'
#!/bin/sh
printf '%s\n' '{"temperature": 30.0, "percentage": 50, "status": "CHARGING"}'
STUB

cat > "$STUB_BIN/pgrep" <<'STUB'
#!/bin/sh
exit "${STUB_PGREP_RC:-1}"
STUB

cat > "$STUB_BIN/pkill" <<'STUB'
#!/bin/sh
if [ -n "${STUB_PKILL_LOG:-}" ]; then
    printf '%s\n' "$*" >> "$STUB_PKILL_LOG"
fi
exit 0
STUB

chmod +x "$STUB_BIN"/*

HOME_DIR="$TMP/home"
mkdir -p "$HOME_DIR" "$TMP/models"
cat > "$HOME_DIR/llama-env.sh" <<'ENV'
export STUB_MARKER="from-llama-env"
export PATH="$STUB_BIN:$PATH"
ENV

MODEL4="$TMP/models/Qwen3.5-4B-Q4_0.gguf"
MODEL2="$TMP/models/Qwen3.5-2B-IQ4_NL.gguf"
: > "$MODEL4"
: > "$MODEL2"
MISSING_MODEL="$TMP/missing.gguf"

ENV_FILE="$TMP/no.env"
LOG="$TMP/home/llama-server.log"
PIDFILE="$TMP/home/llama-server.pid"
GUARD_PIDFILE="$TMP/home/thermal-guard.pid"
GUARD_LOG="$TMP/home/thermal-guard.log"
ARGS_FILE="$TMP/llama-args.txt"
PKILL_LOG="$TMP/pkill.log"
GUARD_MARKER="$TMP/guard-marker"
PORT=18181

BASE_ENV=(
    env
    -u LD_LIBRARY_PATH
    -u ADSP_LIBRARY_PATH
    -u LLAMA_SNAP_ROOT
    -u LLAMA_CURRENT
    -u GGML_HEXAGON_NHMX
    -u GGML_HEXAGON_POWER_MODE
    -u GGML_HEXAGON_FA_SELECT
    -u GGML_HEXAGON_OPLOWER
    -u NPU_HOME
    -u NPU_ENV_FILE
    -u NPU_MODEL
    -u NPU_MODELS_DIR
    -u NPU_HOST
    -u NPU_PORT
    -u NPU_CTX
    -u NPU_PROFILE
    -u NPU_GUARD
    -u NPU_BATTERY_MAX
    -u NPU_BATTERY_RESUME
    -u NPU_GUARD_INTERVAL
    -u NPU_START_TIMEOUT
    -u NPU_LOG
    -u NPU_PIDFILE
    -u NPU_GUARD_PIDFILE
    -u NPU_GUARD_LOG
    -u NPU_ALIAS
    -u NPU_POWER_MODE
    -u NPU_BATCH
    -u NPU_UB
    -u NPU_THREADS
    -u NPU_LLAMA_ENV
    "PATH=$STUB_BIN:$PATH"
    "STUB_BIN=$STUB_BIN"
    "STUB_LLAMA_ARGS=$ARGS_FILE"
    "NPU_HOME=$HOME_DIR"
    "NPU_ENV_FILE=$ENV_FILE"
    "NPU_MODELS_DIR=$TMP/models"
    "NPU_LOG=$LOG"
    "NPU_PIDFILE=$PIDFILE"
    "NPU_GUARD_PIDFILE=$GUARD_PIDFILE"
    "NPU_GUARD_LOG=$GUARD_LOG"
    "NPU_PORT=$PORT"
)

# --- --help ---
run_in out rc "${BASE_ENV[@]}" bash "$REPO_DIR/scripts/start_npu.sh" --help
assert_eq 0 "$rc" "--help exits 0"
assert_contains "$out" "Использование:" "--help mentions usage"
assert_contains "$out" "--battery" "--help mentions --battery"
assert_contains "$out" "--cool" "--help mentions --cool"
assert_contains "$out" "--burst" "--help mentions --burst"
assert_contains "$out" "NPU_HOME" "--help mentions NPU_HOME"

# --- unknown argument ---
run_in out rc "${BASE_ENV[@]}" bash "$REPO_DIR/scripts/start_npu.sh" --does-not-exist
assert_eq 2 "$rc" "unknown argument exits 2"
assert_contains "$out" "Неизвестный аргумент" "unknown argument message"

# --- unknown profile ---
run_in out rc "${BASE_ENV[@]}" NPU_PROFILE=bogus bash "$REPO_DIR/scripts/start_npu.sh"
assert_eq 2 "$rc" "unknown profile exits 2"
assert_contains "$out" "неизвестный профиль" "unknown profile message"

# --- missing model ---
rm -f "$PIDFILE"
run_in out rc "${BASE_ENV[@]}" NPU_GUARD=0 NPU_MODEL="$MISSING_MODEL" \
    bash "$REPO_DIR/scripts/start_npu.sh"
assert_eq 1 "$rc" "missing model exits 1"
assert_contains "$out" "модель не найдена" "missing model message"

# --- already running ---
HEALTH_OK="$TMP/health-ok"
: > "$HEALTH_OK"
rm -f "$PIDFILE"
run_in out rc "${BASE_ENV[@]}" NPU_GUARD=0 NPU_MODEL="$MISSING_MODEL" \
    STUB_HEALTH_FILE="$HEALTH_OK" bash "$REPO_DIR/scripts/start_npu.sh"
assert_eq 0 "$rc" "already running exits 0 even without model"
assert_contains "$out" "уже работает" "already running message"

# --- full start (eco) ---
rm -f "$PIDFILE" "$ARGS_FILE"
run_in out rc "${BASE_ENV[@]}" NPU_GUARD=0 NPU_MODEL="$MODEL4" \
    STUB_HEALTH_PIDFILE="$PIDFILE" bash "$REPO_DIR/scripts/start_npu.sh"
assert_eq 0 "$rc" "eco start exits 0"
assert_contains "$out" "llama-server запущен" "eco start success message"
assert_file_exists "$PIDFILE" "eco start creates pidfile"
assert_file_exists "$ARGS_FILE" "stub llama-server recorded args"
args="$(cat "$ARGS_FILE" 2>/dev/null || true)"
assert_contains "$args" "-dev HTP0 -ngl 99" "args include -dev HTP0 -ngl 99"
assert_contains "$args" "-c 16384" "args include -c 16384"
assert_contains "$args" "-b 512 -ub 128" "args include -b 512 -ub 128"
assert_contains "$args" "-t 4" "args include -t 4"
assert_contains "$args" "--cache-type-k q8_0 --cache-type-v q8_0" "args include q8_0 KV cache"
assert_contains "$args" "--no-host" "args include --no-host"
assert_contains "$args" "--parallel 1" "args include --parallel 1"
assert_contains "$args" "--alias Qwen3.5-4B" "default alias is Qwen3.5-4B"
assert_contains "$args" "STUB_MARKER=from-llama-env" "llama-env.sh was sourced"
assert_contains "$args" "POWER=balanced" "eco profile uses balanced power mode"
stop_stub_server "$PIDFILE"

# --- --burst + 2B alias autodetection ---
rm -f "$PIDFILE" "$ARGS_FILE"
run_in out rc "${BASE_ENV[@]}" NPU_GUARD=0 NPU_MODEL="$MODEL2" \
    STUB_HEALTH_PIDFILE="$PIDFILE" \
    bash "$REPO_DIR/scripts/start_npu.sh" --burst
assert_eq 0 "$rc" "--burst start exits 0"
assert_file_exists "$ARGS_FILE" "burst start recorded args"
args="$(cat "$ARGS_FILE" 2>/dev/null || true)"
assert_contains "$args" "-b 2048 -ub 512" "--burst maps to batch 2048/ub 512"
assert_contains "$args" "-t 6" "--burst maps to 6 threads"
assert_contains "$args" "--alias qwen35-2b-iq4nl" "2B IQ4_NL alias autodetected"
assert_contains "$args" "POWER=burst" "burst profile uses burst power mode"
stop_stub_server "$PIDFILE"

# --- NPU_ALIAS override ---
rm -f "$PIDFILE" "$ARGS_FILE"
run_in out rc "${BASE_ENV[@]}" NPU_GUARD=0 NPU_MODEL="$MODEL4" NPU_ALIAS=myalias \
    STUB_HEALTH_PIDFILE="$PIDFILE" bash "$REPO_DIR/scripts/start_npu.sh"
assert_eq 0 "$rc" "alias override start exits 0"
args="$(cat "$ARGS_FILE" 2>/dev/null || true)"
assert_contains "$args" "--alias myalias" "NPU_ALIAS overrides alias"
assert_not_contains "$args" "--alias Qwen3.5-4B" "default alias not used with override"
stop_stub_server "$PIDFILE"

# --- guard launch ---
cat > "$HOME_DIR/thermal_guard.sh" <<'GUARD'
#!/bin/sh
printf 'guard launched\n' >> "${GUARD_MARKER_FILE:?}"
exit 0
GUARD
rm -f "$GUARD_MARKER" "$PIDFILE" "$ARGS_FILE"
run_in out rc "${BASE_ENV[@]}" NPU_GUARD=1 NPU_MODEL="$MODEL4" \
    STUB_HEALTH_PIDFILE="$PIDFILE" GUARD_MARKER_FILE="$GUARD_MARKER" \
    bash "$REPO_DIR/scripts/start_npu.sh"
assert_eq 0 "$rc" "start with guard exits 0"
for _ in 1 2 3 4 5 6 7 8 9 10; do
    [ -f "$GUARD_MARKER" ] && break
    sleep 0.1
done
assert_file_exists "$GUARD_MARKER" "thermal guard was launched"
stop_stub_server "$PIDFILE"

# --- --stop when not running ---
rm -f "$PIDFILE" "$GUARD_PIDFILE" "$PKILL_LOG"
run_in out rc "${BASE_ENV[@]}" STUB_PGREP_RC=1 STUB_PKILL_LOG="$PKILL_LOG" \
    bash "$REPO_DIR/scripts/start_npu.sh" --stop
assert_eq 0 "$rc" "--stop without server exits 0"
assert_contains "$out" "не запущен" "--stop without server reports not running"

# --- --stop with running server (stubbed pgrep/pkill) ---
rm -f "$PKILL_LOG"
printf '%s\n' 999999 > "$PIDFILE"
run_in out rc "${BASE_ENV[@]}" STUB_PGREP_RC=0 STUB_PKILL_LOG="$PKILL_LOG" \
    bash "$REPO_DIR/scripts/start_npu.sh" --stop
assert_eq 0 "$rc" "--stop with server exits 0"
assert_contains "$out" "llama-server остановлен" "--stop reports server stopped"
pkills="$(cat "$PKILL_LOG" 2>/dev/null || true)"
assert_contains "$pkills" "-CONT -x llama-server" "--stop sends SIGCONT"
assert_contains "$pkills" "-TERM -x llama-server" "--stop sends SIGTERM"
assert_contains "$pkills" "-KILL -x llama-server" "--stop sends SIGKILL"
assert_file_missing "$PIDFILE" "--stop removes server pidfile"

# --- --stop kills guard via NPU_GUARD_PIDFILE ---
sleep 30 &
gpid=$!
CLEANUP_PIDS+=("$gpid")
printf '%s\n' "$gpid" > "$GUARD_PIDFILE"
rm -f "$PIDFILE" "$PKILL_LOG"
run_in out rc "${BASE_ENV[@]}" STUB_PGREP_RC=1 STUB_PKILL_LOG="$PKILL_LOG" \
    bash "$REPO_DIR/scripts/start_npu.sh" --stop
assert_eq 0 "$rc" "--stop with guard exits 0"
dead=0
for _ in 1 2 3 4 5 6 7 8 9 10; do
    if ! kill -0 "$gpid" 2>/dev/null; then
        dead=1
        break
    fi
    sleep 0.1
done
assert_eq 1 "$dead" "--stop kills guard process from pidfile"
assert_file_missing "$GUARD_PIDFILE" "--stop removes guard pidfile"

# --- --temps ---
rm -f "$GUARD_PIDFILE" "$GUARD_LOG"
run_in out rc "${BASE_ENV[@]}" bash "$REPO_DIR/scripts/start_npu.sh" --temps
assert_eq 0 "$rc" "--temps exits 0"
assert_contains "$out" "Температуры:" "--temps prints temperatures header"
assert_contains "$out" "Страж:" "--temps prints guard status"
assert_contains "$out" "Страж: не запущен" "--temps reports guard not running"

finish_tests
