#!/data/data/com.termux/files/usr/bin/bash
# tests/test_status_npu.sh — тесты scripts/status_npu.sh на изолированном окружении и заглушках.
set -u

# shellcheck source=/dev/null
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"
out=""
rc=0

CLEANUP_PIDS=()
cleanup() {
    local p
    if [ "${#CLEANUP_PIDS[@]}" -gt 0 ]; then
        for p in "${CLEANUP_PIDS[@]}"; do
            [ -n "$p" ] && kill "$p" 2>/dev/null || true
        done
    fi
    cleanup_tmp_dirs
}
trap cleanup EXIT

TMP="$(make_temp_dir)" || { echo "не удалось создать temp dir" >&2; exit 1; }

STUB="$TMP/stub"
mkdir -p "$STUB"

cat > "$STUB/pgrep" <<'STUB'
#!/bin/sh
if [ "${STUB_PGREP_MODE:-fail}" = "run" ]; then
    case " $* " in
        *" -a "*)
            printf '%s\n' "${STUB_PGREP_PS:-1 llama-server --port 8080}"
            exit 0
            ;;
        *)
            printf '%s\n' "${STUB_PGREP_PID:-1}"
            exit 0
            ;;
    esac
fi
exit 1
STUB

cat > "$STUB/curl" <<'STUB'
#!/bin/sh
case " $* " in
    *"/health"*)
        exit 0
        ;;
    *"/v1/models"*)
        printf '%s\n' '{"data":[{"id":"Qwen3.5-4B"}]}'
        exit 0
        ;;
esac
exit 0
STUB

cat > "$STUB/termux-battery-status" <<'STUB'
#!/bin/sh
cat <<'JSON'
{
  "temperature": 33.5,
  "percentage": 80,
  "plugged": "PLUGGED_AC",
  "status": "CHARGING"
}
JSON
STUB

chmod +x "$STUB"/*

HOME_DIR="$TMP/home"
mkdir -p "$HOME_DIR"
ENV_FILE="$TMP/no.env"
LOG="$HOME_DIR/llama-server.log"
GUARD_PIDFILE="$HOME_DIR/thermal-guard.pid"
GUARD_LOG="$HOME_DIR/thermal-guard.log"
PORT=18182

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
    "PATH=$STUB:$PATH"
    "NPU_HOME=$HOME_DIR"
    "NPU_ENV_FILE=$ENV_FILE"
    "NPU_LOG=$LOG"
    "NPU_GUARD_PIDFILE=$GUARD_PIDFILE"
    "NPU_GUARD_LOG=$GUARD_LOG"
    "NPU_PORT=$PORT"
)

# --- not running ---
rm -f "$GUARD_PIDFILE" "$GUARD_LOG"
run_in out rc "${BASE_ENV[@]}" bash "$REPO_DIR/scripts/status_npu.sh"
assert_eq 0 "$rc" "status exits 0 when not running"
assert_contains "$out" "не запущен" "status reports not running"

# --- running with healthy API, models, battery, timing log ---
cat > "$LOG" <<'LOG'
load_tensors: offloaded
prompt eval time =   123.45 ms /   100 tokens (1.23 ms per token)
eval time =    50.67 ms /    10 tokens (5.07 ms per token)
LOG
run_in out rc "${BASE_ENV[@]}" STUB_PGREP_MODE=run STUB_PGREP_PID="$$" \
    STUB_PGREP_PS="$$ llama-server --port 18182" \
    bash "$REPO_DIR/scripts/status_npu.sh"
assert_eq 0 "$rc" "status exits 0 when running"
assert_contains "$out" "здоров" "status reports healthy API"
assert_contains "$out" "Qwen3.5-4B" "status lists model id"
assert_contains "$out" "33.5" "status prints battery temperature"
assert_contains "$out" "=== память ===" "status prints memory section"
assert_contains "$out" "=== температура ===" "status prints temperature section"
assert_contains "$out" "=== последние тайминги" "status prints timings section"
assert_contains "$out" "prompt eval time =" "status prints timing line from log"

# --- guard active ---
sleep 30 &
gpid=$!
CLEANUP_PIDS+=("$gpid")
printf '%s\n' "$gpid" > "$GUARD_PIDFILE"
printf '%s\n' "guard: battery 36.0C below 40C, running" > "$GUARD_LOG"
run_in out rc "${BASE_ENV[@]}" STUB_PGREP_MODE=fail \
    bash "$REPO_DIR/scripts/status_npu.sh"
assert_eq 0 "$rc" "status exits 0 with active guard"
assert_contains "$out" "активен" "status reports guard active"
assert_contains "$out" "guard: battery 36.0C below 40C, running" "status shows guard log line"
kill "$gpid" 2>/dev/null || true

finish_tests
