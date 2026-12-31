#!/data/data/com.termux/files/usr/bin/bash
# status_npu.sh — краткий статус llama-server: API, процесс, страж, память, температура.
set -u

NPU_HOME="${NPU_HOME:-$HOME/.poco-f6-npu}"
NPU_ENV_FILE="${NPU_ENV_FILE:-$NPU_HOME/npu.env}"
if [ -f "$NPU_ENV_FILE" ]; then
    # shellcheck disable=SC1090
    . "$NPU_ENV_FILE"
fi
NPU_HOST="${NPU_HOST:-127.0.0.1}"
NPU_PORT="${NPU_PORT:-8080}"
NPU_LOG="${NPU_LOG:-$NPU_HOME/llama-server.log}"
NPU_GUARD_PIDFILE="${NPU_GUARD_PIDFILE:-$NPU_HOME/thermal-guard.pid}"
NPU_GUARD_LOG="${NPU_GUARD_LOG:-$NPU_HOME/thermal-guard.log}"
URL="http://${NPU_HOST}:${NPU_PORT}"

echo "=== llama-server ==="
if pgrep -x llama-server >/dev/null 2>&1; then
    pgrep -a llama-server | head -1
    PID="$(pgrep -x llama-server | head -1)"
    grep -E "VmRSS|VmSwap|Threads" "/proc/$PID/status" 2>/dev/null | sed 's/^/  /'
    if curl -sf --max-time 3 "${URL}/health" >/dev/null 2>&1; then
        echo "  API: ${URL}/v1 — здоров"
        if command -v python3 >/dev/null 2>&1; then
            curl -sf --max-time 3 "${URL}/v1/models" 2>/dev/null | python3 -c '
import json, sys
try:
    data = json.load(sys.stdin)
    ids = [m.get("id", "?") for m in data.get("data", [])]
    print("  Модели: " + ", ".join(ids))
except Exception:
    pass
' 2>/dev/null
        fi
    else
        echo "  API: ${URL}/health не отвечает (сервер ещё грузится или на паузе стража?)"
    fi
else
    echo "  не запущен"
fi

echo
echo "=== термо-страж ==="
if [ -f "$NPU_GUARD_PIDFILE" ] && kill -0 "$(cat "$NPU_GUARD_PIDFILE" 2>/dev/null)" 2>/dev/null; then
    echo "  активен (PID $(cat "$NPU_GUARD_PIDFILE")): пауза ≥${NPU_BATTERY_MAX:-40} °C, возврат ≤${NPU_BATTERY_RESUME:-38.5} °C"
    tail -3 "$NPU_GUARD_LOG" 2>/dev/null | sed 's/^/  /'
else
    echo "  не запущен"
fi

echo
echo "=== батарея ==="
if command -v termux-battery-status >/dev/null 2>&1; then
    termux-battery-status 2>/dev/null | grep -E '"(temperature|percentage|plugged|status)"' | sed 's/^/  /'
else
    echo "  termux-battery-status не найден"
fi

echo
echo "=== память ==="
grep -E "MemTotal|MemFree|MemAvailable|SwapTotal|SwapFree" /proc/meminfo 2>/dev/null | sed 's/^/  /'

echo
echo "=== температура ==="
for z in /sys/class/thermal/thermal_zone*; do
    n=$(cat "$z/type" 2>/dev/null) || continue
    t=$(cat "$z/temp" 2>/dev/null) || continue
    case "$n" in
        *nsphvx*|*nsphmx*|*gpuss*|*cpuss*|*socd*|*battery*|*ddr*)
            printf '  %-20s %d.%d °C\n' "$n" $((t / 1000)) $(( (t % 1000) / 100 ))
            ;;
    esac
done

echo
echo "=== последние тайминги (лог) ==="
grep -E "prompt eval time|eval time|n_gen =|n_ctx_slot|power mode" "$NPU_LOG" 2>/dev/null | tail -8 | sed 's/^/  /' || true
