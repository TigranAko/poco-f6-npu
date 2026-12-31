#!/data/data/com.termux/files/usr/bin/bash
# thermal_guard.sh — следит за температурой батареи и ставит llama-server на паузу,
# чтобы аккумулятор не уходил выше порога. Пауза через SIGSTOP: модель остаётся
# загруженной, KV-кэш сохраняется, после остывания работа продолжается (SIGCONT).
#
# Пороги:
#   NPU_BATTERY_MAX     — температура паузы, °C (по умолчанию 40)
#   NPU_BATTERY_RESUME  — температура возврата, °C (по умолчанию 38.5)
#   NPU_GUARD_INTERVAL  — период опроса, с (по умолчанию 15)
#   NPU_GUARD_LOG       — лог (по умолчанию $NPU_HOME/thermal-guard.log)
#   NPU_GUARD_PIDFILE   — pid-файл (по умолчанию $NPU_HOME/thermal-guard.pid)
#
# Требования: termux-api (termux-battery-status) и python3.
set -u

NPU_HOME="${NPU_HOME:-$HOME/.poco-f6-npu}"
HIGH="${NPU_BATTERY_MAX:-40}"
LOW="${NPU_BATTERY_RESUME:-38.5}"
INTERVAL="${NPU_GUARD_INTERVAL:-15}"
LOG="${NPU_GUARD_LOG:-$NPU_HOME/thermal-guard.log}"
PIDFILE="${NPU_GUARD_PIDFILE:-$NPU_HOME/thermal-guard.pid}"

if ! command -v termux-battery-status >/dev/null 2>&1; then
    echo "thermal_guard: termux-battery-status не найден (pkg install termux-api)" >&2
    exit 1
fi
if ! command -v python3 >/dev/null 2>&1; then
    echo "thermal_guard: python3 не найден (pkg install python)" >&2
    exit 1
fi

mkdir -p "$NPU_HOME" "$(dirname "$LOG")" "$(dirname "$PIDFILE")"

log() { printf '%s %s\n' "$(date '+%F %T')" "$*" >>"$LOG"; }

if [ -f "$PIDFILE" ] && kill -0 "$(cat "$PIDFILE" 2>/dev/null)" 2>/dev/null; then
    exit 0
fi
echo $$ >"$PIDFILE"
trap 'rm -f "$PIDFILE"' EXIT
trap 'exit 0' INT TERM

battery_temp() {
    termux-battery-status 2>/dev/null |
        python3 -c 'import sys,json;print(json.load(sys.stdin).get("temperature",""))' 2>/dev/null
}

ge() { python3 -c "import sys; sys.exit(0 if float('$1') >= float('$2') else 1)"; }
le() { python3 -c "import sys; sys.exit(0 if float('$1') <= float('$2') else 1)"; }

log "guard start: pause>=${HIGH}C, resume<=${LOW}C, interval=${INTERVAL}s"
paused=0
while :; do
    if ! pgrep -x llama-server >/dev/null 2>&1; then
        log "llama-server is gone, guard stops"
        break
    fi
    t=$(battery_temp)
    [ -z "$t" ] && { sleep "$INTERVAL"; continue; }
    if [ "$paused" -eq 0 ] && ge "$t" "$HIGH"; then
        pkill -STOP -x llama-server 2>/dev/null && log "battery ${t}C >= ${HIGH}C: paused"
        paused=1
    elif [ "$paused" -eq 1 ] && le "$t" "$LOW"; then
        pkill -CONT -x llama-server 2>/dev/null && log "battery ${t}C <= ${LOW}C: resumed"
        paused=0
    fi
    sleep "$INTERVAL"
done
