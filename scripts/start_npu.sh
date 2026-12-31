#!/data/data/com.termux/files/usr/bin/bash
# start_npu.sh — запуск llama-server на Hexagon HTP0 (Poco F6 / SM8635, Hexagon v73).
# По умолчанию: Qwen3.5-4B Q4_0, 16K, профиль eco (меньше греется).
# 5K prefill ≈ 3.5 мин, decode ≈ 11–12 tok/s на коротком контексте. Это NPU (HTP0), не CPU.
#
# Использование:
#   start_npu.sh              запустить (eco: balanced, ub 128, 4 потока)
#   start_npu.sh --battery    режим заботы о батарее (power_saver, ub 64, 2 потока)
#   start_npu.sh --cool       быстрее, чуть теплее (sustained_high_performance, ub 256)
#   start_npu.sh --burst      максимальная скорость (burst, ub 512, 6 потоков)
#   start_npu.sh --temps      показать температуры NPU/CPU/батареи
#   start_npu.sh --stop       остановить сервер и термо-страж
#
# Термо-страж включён: при батарее ≥40 °C сервер ставится на паузу (SIGSTOP),
# при ≤38.5 °C продолжает. Отключить: NPU_GUARD=0 start_npu.sh
# Больше контекста: NPU_CTX=24576 start_npu.sh   (осторожно: swap; 32K не рекомендуется)
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SELF="$SCRIPT_DIR/$(basename "$0")"
NPU_HOME="${NPU_HOME:-$HOME/.poco-f6-npu}"
NPU_ENV_FILE="${NPU_ENV_FILE:-$NPU_HOME/npu.env}"

# Пользовательский конфиг (config/npu.env.example). Переменные окружения имеют приоритет.
if [ -f "$NPU_ENV_FILE" ]; then
    # shellcheck disable=SC1090
    . "$NPU_ENV_FILE"
fi

: "${NPU_MODELS_DIR:=$HOME/llms}"
: "${NPU_MODEL:=$NPU_MODELS_DIR/Qwen3.5-4B-Q4_0.gguf}"
: "${NPU_HOST:=127.0.0.1}"
: "${NPU_PORT:=8080}"
: "${NPU_CTX:=16384}"
: "${NPU_PROFILE:=eco}"
: "${NPU_GUARD:=1}"
: "${NPU_BATTERY_MAX:=40}"
: "${NPU_BATTERY_RESUME:=38.5}"
: "${NPU_GUARD_INTERVAL:=15}"
: "${NPU_START_TIMEOUT:=180}"
: "${NPU_LOG:=$NPU_HOME/llama-server.log}"
: "${NPU_PIDFILE:=$NPU_HOME/llama-server.pid}"
: "${NPU_GUARD_PIDFILE:=$NPU_HOME/thermal-guard.pid}"
: "${NPU_GUARD_LOG:=$NPU_HOME/thermal-guard.log}"

export NPU_HOME NPU_MODEL NPU_LOG NPU_PIDFILE
export NPU_GUARD_PIDFILE NPU_GUARD_LOG
export NPU_BATTERY_MAX NPU_BATTERY_RESUME NPU_GUARD_INTERVAL

PROFILE="${NPU_PROFILE:-eco}"
ACTION="start"

usage() {
    cat <<'EOF'
start_npu.sh — llama-server на Hexagon HTP0 (Poco F6, SM8635, Hexagon v73)

Использование:
  start_npu.sh              запустить (профиль eco: balanced, batch 512, ub 128, 4 потока)
  start_npu.sh --battery    забота о батарее (power_saver, batch 256, ub 64, 2 потока)
  start_npu.sh --cool       быстрее (sustained_high_performance, batch 1024, ub 256)
  start_npu.sh --burst      максимум скорости (burst, batch 2048, ub 512, 6 потоков)
  start_npu.sh --temps      температуры NPU/CPU/батареи и статус стража
  start_npu.sh --stop       остановить llama-server и термо-страж
  start_npu.sh --help       эта справка

Переменные окружения:
  NPU_HOME          каталог runtime/логов (по умолчанию ~/.poco-f6-npu)
  NPU_ENV_FILE      файл конфига (по умолчанию $NPU_HOME/npu.env)
  NPU_MODEL         путь к GGUF (по умолчанию ~/llms/Qwen3.5-4B-Q4_0.gguf)
  NPU_ALIAS         alias для /v1/models (определяется по имени модели)
  NPU_CTX           размер контекста (по умолчанию 16384; 24576+ — риск swap)
  NPU_HOST/PORT     адрес API (по умолчанию 127.0.0.1:8080)
  NPU_GUARD=0       отключить термо-страж
  NPU_BATTERY_MAX   порог паузы по батарее, °C (по умолчанию 40)
  NPU_BATTERY_RESUME порог возврата, °C (по умолчанию 38.5)
EOF
}

show_temps() {
    local f t zone v
    for f in /sys/class/thermal/thermal_zone*/type; do
        [ -r "$f" ] || continue
        t=$(cat "$f" 2>/dev/null) || continue
        case "$t" in
            nsphvx-*|nsphmx-*|cpuss-*|gpuss-*|aoss-*|cpu-2-*)
                zone="${f%type}"
                v=$(cat "${zone}temp" 2>/dev/null) || continue
                printf "  %-16s %d.%d °C\n" "$t" $((v / 1000)) $(( (v % 1000) / 100 ))
                ;;
        esac
    done
}

guard_active() {
    [ -f "$NPU_GUARD_PIDFILE" ] &&
        kill -0 "$(cat "$NPU_GUARD_PIDFILE" 2>/dev/null)" 2>/dev/null
}

stop_server() {
    local gpid
    if [ -f "$NPU_GUARD_PIDFILE" ]; then
        gpid="$(cat "$NPU_GUARD_PIDFILE" 2>/dev/null || true)"
        if [ -n "$gpid" ] && kill -0 "$gpid" 2>/dev/null; then
            kill "$gpid" 2>/dev/null || true
        fi
        rm -f "$NPU_GUARD_PIDFILE"
    fi
    pkill -f "$NPU_HOME/thermal_guard.sh" 2>/dev/null || true

    if pgrep -x llama-server >/dev/null 2>&1; then
        # Сначала снять возможную паузу SIGSTOP, иначе TERM не обработается сразу.
        pkill -CONT -x llama-server 2>/dev/null || true
        pkill -TERM -x llama-server 2>/dev/null || true
        sleep 1
        pkill -KILL -x llama-server 2>/dev/null || true
        rm -f "$NPU_PIDFILE"
        echo "llama-server остановлен."
    else
        echo "llama-server не запущен."
    fi
    command -v termux-wake-unlock >/dev/null 2>&1 && termux-wake-unlock 2>/dev/null
}

while [ $# -gt 0 ]; do
    case "$1" in
        --cool)             PROFILE="cool" ;;
        --eco)              PROFILE="eco" ;;
        --battery|--care)   PROFILE="battery" ;;
        --burst|--fast)     PROFILE="burst" ;;
        --stop|-s|stop)     ACTION="stop" ;;
        --temps|--temp)     ACTION="temps" ;;
        --help|-h)          ACTION="help" ;;
        *)
            echo "Неизвестный аргумент: $1" >&2
            usage >&2
            exit 2
            ;;
    esac
    shift
done

case "$ACTION" in
    help)
        usage
        exit 0
        ;;
    stop)
        stop_server
        exit 0
        ;;
    temps)
        echo "Температуры:"
        show_temps
        if command -v termux-battery-status >/dev/null 2>&1; then
            termux-battery-status 2>/dev/null | grep -E '"(temperature|percentage|status)"'
        fi
        if guard_active; then
            echo "Страж: активен (пауза при батарее ≥${NPU_BATTERY_MAX} °C, возврат ≤${NPU_BATTERY_RESUME} °C)"
            tail -3 "$NPU_GUARD_LOG" 2>/dev/null | sed 's/^/  /'
        else
            echo "Страж: не запущен"
        fi
        exit 0
        ;;
esac

case "$PROFILE" in
    cool)
        POWER_MODE="${NPU_POWER_MODE:-sustained_high_performance}"
        BATCH="${NPU_BATCH:-1024}"
        UB="${NPU_UB:-256}"
        THREADS="${NPU_THREADS:-4}"
        ;;
    eco)
        POWER_MODE="${NPU_POWER_MODE:-balanced}"
        BATCH="${NPU_BATCH:-512}"
        UB="${NPU_UB:-128}"
        THREADS="${NPU_THREADS:-4}"
        ;;
    battery)
        POWER_MODE="${NPU_POWER_MODE:-power_saver}"
        BATCH="${NPU_BATCH:-256}"
        UB="${NPU_UB:-64}"
        THREADS="${NPU_THREADS:-2}"
        ;;
    burst)
        POWER_MODE="${NPU_POWER_MODE:-burst}"
        BATCH="${NPU_BATCH:-2048}"
        UB="${NPU_UB:-512}"
        THREADS="${NPU_THREADS:-6}"
        ;;
    *)
        echo "Ошибка: неизвестный профиль NPU_PROFILE=$PROFILE (ожидается eco|cool|battery|burst)" >&2
        exit 2
        ;;
esac

MODEL="$NPU_MODEL"
ALIAS="${NPU_ALIAS:-}"
if [ -z "$ALIAS" ]; then
    case "$(basename "$MODEL")" in
        *3D-Coder*)        ALIAS="3dcoder" ;;
        *2B*IQ4_NL*|*2B*iq4_nl*) ALIAS="qwen35-2b-iq4nl" ;;
        *2B*Q8_0*)         ALIAS="qwen35-2b-q8" ;;
        *2B*Q4_0*)         ALIAS="qwen35-2b" ;;
        *2B*)              ALIAS="qwen35-2b" ;;
        *)                 ALIAS="Qwen3.5-4B" ;;
    esac
fi

URL="http://${NPU_HOST}:${NPU_PORT}"
LOG="$NPU_LOG"

if ! command -v curl >/dev/null 2>&1; then
    echo "Ошибка: не найден curl (pkg install curl)" >&2
    exit 1
fi

# Уже работает — не поднимаем второй экземпляр.
if curl -sf --max-time 2 "${URL}/health" >/dev/null 2>&1; then
    echo "llama-server уже работает: ${URL}/v1"
    echo "Остановить: $SELF --stop"
    exit 0
fi

if [ ! -f "$MODEL" ]; then
    echo "Ошибка: модель не найдена: $MODEL" >&2
    echo "Скачать: $SCRIPT_DIR/fetch-model.sh qwen35-4b-q4_0  (или укажите NPU_MODEL)" >&2
    exit 1
fi

# Ищем llama-env.sh: сначала установленная копия в NPU_HOME, затем рядом со скриптом.
LLAMA_ENV_FILE="${NPU_LLAMA_ENV:-}"
if [ -z "$LLAMA_ENV_FILE" ]; then
    if [ -f "$NPU_HOME/llama-env.sh" ]; then
        LLAMA_ENV_FILE="$NPU_HOME/llama-env.sh"
    elif [ -f "$SCRIPT_DIR/llama-env.sh" ]; then
        LLAMA_ENV_FILE="$SCRIPT_DIR/llama-env.sh"
    else
        echo "Ошибка: не найден llama-env.sh (ожидается в $NPU_HOME или $SCRIPT_DIR)" >&2
        echo "Установите runtime: $SCRIPT_DIR/install.sh" >&2
        exit 1
    fi
fi

# Пути к libggml-hexagon, libggml-htp-v73.so и бинарникам llama.cpp.
# shellcheck disable=SC1090
. "$LLAMA_ENV_FILE"

if ! command -v llama-server >/dev/null 2>&1; then
    echo "Ошибка: llama-server не найден. Установите runtime:" >&2
    echo "  $SCRIPT_DIR/install.sh   (или $SCRIPT_DIR/update-llama.sh b13024)" >&2
    exit 1
fi

# Проверенная конфигурация v73:
# - HMX на v73 даёт мусор → только HVX (NHMX=0);
# - FA_SELECT=3 (W8A8 → FP16 → HVX → CPU), FA_SELECT=2 медленнее;
# - OPLOWER=1 (FP16 internal) быстрее, чем 0;
# - burst быстрее sustained_high_performance;
# - VMEM=0 не использовать: fastrpc_mmap/buffer mapping failed;
# - 32K/48K/64K загружаются с q8_0 KV при --parallel 1, но на 12 ГБ уходят в swap;
#   генерация проверена на 32K, 48K/64K — только загрузка.
export GGML_HEXAGON_NHMX=0
export GGML_HEXAGON_POWER_MODE="$POWER_MODE"
export GGML_HEXAGON_FA_SELECT=3
export GGML_HEXAGON_OPLOWER=1

# Каталог для логов/pid существует?
mkdir -p "$NPU_HOME" "$(dirname "$LOG")"

if command -v termux-wake-lock >/dev/null 2>&1; then
    termux-wake-lock 2>/dev/null || true
fi

: > "$LOG"
nohup llama-server \
    -m "$MODEL" \
    -dev HTP0 -ngl 99 \
    -c "$NPU_CTX" -b "$BATCH" -ub "$UB" -fa on \
    --cache-type-k q8_0 --cache-type-v q8_0 \
    --no-host --jinja -t "$THREADS" \
    --host "$NPU_HOST" --port "$NPU_PORT" \
    --parallel 1 --alias "$ALIAS" \
    --temp 0.2 --top-p 0.9 --top-k 20 --repeat-penalty 1.05 \
    --reasoning-budget 0 \
    --metrics --no-webui \
    >>"$LOG" 2>&1 &
PID=$!
echo "$PID" > "$NPU_PIDFILE"

ok=0
for _ in $(seq 1 "$NPU_START_TIMEOUT"); do
    if curl -sf --max-time 2 "${URL}/health" >/dev/null 2>&1; then
        ok=1
        break
    fi
    if ! kill -0 "$PID" 2>/dev/null; then
        break
    fi
    sleep 1
done

if [ "$ok" != 1 ]; then
    echo "Ошибка запуска llama-server. Последние строки лога ($LOG):" >&2
    tail -25 "$LOG" >&2
    kill "$PID" 2>/dev/null || true
    rm -f "$NPU_PIDFILE"
    command -v termux-wake-unlock >/dev/null 2>&1 && termux-wake-unlock 2>/dev/null
    exit 1
fi

# Термо-страж: пауза при перегреве батареи.
GUARD_STATE="выключен (NPU_GUARD=0)"
if [ "${NPU_GUARD:-1}" != "0" ]; then
    GUARD_SCRIPT=""
    if [ -f "$NPU_HOME/thermal_guard.sh" ]; then
        GUARD_SCRIPT="$NPU_HOME/thermal_guard.sh"
    elif [ -f "$SCRIPT_DIR/thermal_guard.sh" ]; then
        GUARD_SCRIPT="$SCRIPT_DIR/thermal_guard.sh"
    fi
    if [ -z "$GUARD_SCRIPT" ]; then
        GUARD_STATE="не найден thermal_guard.sh"
        echo "Предупреждение: thermal_guard.sh не найден, сервер запущен без стража." >&2
    elif ! command -v termux-battery-status >/dev/null 2>&1; then
        GUARD_STATE="недоступен (нет termux-battery-status; pkg install termux-api)"
        echo "Предупреждение: termux-battery-status не найден — термо-страж не запущен." >&2
    elif ! command -v python3 >/dev/null 2>&1; then
        GUARD_STATE="недоступен (нет python3)"
        echo "Предупреждение: python3 не найден — термо-страж не запущен." >&2
    else
        nohup bash "$GUARD_SCRIPT" >/dev/null 2>&1 &
        sleep 0.3
        if guard_active; then
            GUARD_STATE="пауза при батарее ≥${NPU_BATTERY_MAX} °C, возврат ≤${NPU_BATTERY_RESUME} °C"
        else
            GUARD_STATE="не запустился (см. $NPU_GUARD_LOG)"
        fi
    fi
fi

cat <<EOF

✅ llama-server запущен и готов к OpenCode

   PID:       $PID
   API:       ${URL}/v1
   Модель:    $(basename "$MODEL") (HTP0 / Hexagon v73)
   Alias:     $ALIAS
   Контекст:  $NPU_CTX, слот 1, KV q8_0
   Профиль:   $PROFILE ($POWER_MODE, batch=$BATCH, ub=$UB, threads=$THREADS)
   Страж:     $GUARD_STATE
   Лог:       $LOG

   Проверка:  curl -s ${URL}/health
              curl -s ${URL}/v1/models
   Быстрее, но теплее:        $SELF --cool
   Максимальная скорость:     $SELF --burst
   Забота о батарее:          $SELF --battery
   Температуры:               $SELF --temps
   Больше контекста (медленнее prefill, риск swap): NPU_CTX=24576 $SELF
   Остановить: $SELF --stop
EOF
