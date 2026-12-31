#!/data/data/com.termux/files/usr/bin/bash
# check-device.sh — проверка пригодности устройства для llama.cpp Hexagon (Poco F6 / SM8635 / v73).
# Ничего не меняет: только читает свойства, файлы и делает безвредную пробу unsigned PD.
# Коды возврата: 0 — критичных проблем нет (могут быть WARN), 1 — есть FAIL.
set -u

NPU_HOME="${NPU_HOME:-$HOME/.poco-f6-npu}"
NPU_ENV_FILE="${NPU_ENV_FILE:-$NPU_HOME/npu.env}"
if [ -f "$NPU_ENV_FILE" ]; then
    # shellcheck disable=SC1090
    . "$NPU_ENV_FILE"
fi
LLAMA_SNAP_ROOT="$NPU_HOME/llama-snap"
LLAMA_CURRENT="$LLAMA_SNAP_ROOT/current"
NPU_MODELS_DIR="${NPU_MODELS_DIR:-$HOME/llms}"
NPU_MODEL="${NPU_MODEL:-$NPU_MODELS_DIR/Qwen3.5-4B-Q4_0.gguf}"

fails=0
warns=0

ok()   { printf '  [ OK ]   %s\n' "$*"; }
warn() { printf '  [ WARN ] %s\n' "$*"; warns=$((warns + 1)); }
fail() { printf '  [ FAIL ] %s\n' "$*"; fails=$((fails + 1)); }
info() { printf '  [ -- ]   %s\n' "$*"; }

prop() { getprop "$1" 2>/dev/null | tr -d '\r'; }

echo "=== Устройство ==="
SOC="$(prop ro.soc.model)"
VENDOR="$(prop ro.soc.manufacturer)"
DEVICE="$(prop ro.product.device)"
MODEL_NAME="$(prop ro.product.model)"
PLATFORM="$(prop ro.board.platform)"
ANDROID="$(prop ro.build.version.release)"
info "Модель: ${MODEL_NAME:-?} (${DEVICE:-?}), SoC: ${VENDOR:-?} ${SOC:-?}, platform: ${PLATFORM:-?}, Android ${ANDROID:-?}"

case "$SOC" in
    SM8635) ok "SoC SM8635 (Snapdragon 8s Gen 3, Hexagon v73)" ;;
    "")     fail "Не удалось прочитать ro.soc.model" ;;
    *)      warn "SoC $SOC — не SM8635; скрипты и флаги проверены только на Poco F6 (SM8635, Hexagon v73)" ;;
esac

case "$DEVICE" in
    peridot) ok "Кодовое имя peridot (Poco F6 / Redmi Turbo 3)" ;;
    "")      warn "Не удалось прочитать ro.product.device" ;;
    *)       warn "Кодовое имя $DEVICE — не peridot; возможны отличия в прошивке/FastRPC" ;;
esac

if [ -n "${PREFIX:-}" ] && printf '%s' "$PREFIX" | grep -q 'com.termux'; then
    ok "Запуск из Termux ($PREFIX)"
else
    warn "Окружение не похоже на Termux (PREFIX=${PREFIX:-не задан}); нужны termux-api и пути Android"
fi

echo
echo "=== Память ==="
MEM_KB="$(awk '/^MemTotal:/ {print $2}' /proc/meminfo 2>/dev/null)"
if [ -n "$MEM_KB" ]; then
    MEM_GB="$(awk -v kb="$MEM_KB" 'BEGIN{printf "%.1f", kb/1024/1024}')"
    if [ "$MEM_KB" -ge $((10 * 1024 * 1024)) ]; then
        ok "RAM: ${MEM_GB} ГиБ (12 ГБ рекомендуется; 16K контекст — практический предел)"
    else
        warn "RAM: ${MEM_GB} ГиБ — меньше 10 ГБ; 4B/16K может не поместиться"
    fi
else
    fail "Не удалось прочитать /proc/meminfo"
fi
awk '/^MemAvailable:|^SwapTotal:|^SwapFree:/ {printf "  [ -- ]   %s %d МБ\n", $1, $2/1024}' /proc/meminfo 2>/dev/null

echo
echo "=== FastRPC / Hexagon ==="
if [ -r /vendor/lib64/libcdsprpc.so ]; then
    ok "libcdsprpc.so читается из /vendor/lib64"
else
    fail "Нет доступа к /vendor/lib64/libcdsprpc.so — FastRPC/llama.cpp Hexagon не заработает"
fi

if grep -q '^libcdsprpc.so$' /vendor/etc/public.libraries.txt 2>/dev/null; then
    ok "libcdsprpc.so в /vendor/etc/public.libraries.txt"
else
    warn "libcdsprpc.so не найден в public.libraries.txt (обычно всё равно работает через копию в runtime/lib)"
fi

if command -v python3 >/dev/null 2>&1 &&
    python3 -c 'import os,sys; sys.exit(0 if any("V73" in n for n in os.listdir("/vendor/lib/rfsa/adsp")) else 1)' 2>/dev/null; then
    ok "В /vendor/lib/rfsa/adsp есть скелеты Hexagon V73"
else
    warn "В /vendor/lib/rfsa/adsp не видно *V73* — проверьте, что Hexagon действительно v73"
fi

# Наличие /dev/adsprpc-smd с EACCES — норма: libcdsprpc ходит через vendor HAL.
if [ -e /dev/adsprpc-smd ] && [ ! -r /dev/adsprpc-smd ]; then
    info "/dev/adsprpc-smd недоступен напрямую — это нормально, используется vendor HAL"
fi

if [ "${ADSP_LIBRARY_PATH:-}" = "" ]; then
    info "ADSP_LIBRARY_PATH сейчас не задан (start_npu.sh выставит ровно один каталог runtime/lib)"
elif printf '%s' "$ADSP_LIBRARY_PATH" | grep -q ':'; then
    warn "ADSP_LIBRARY_PATH содержит ':'. Нужен ровно один каталог, иначе ошибка 0x80000406"
else
    ok "ADSP_LIBRARY_PATH — один каталог"
fi

echo
echo "=== Runtime llama.cpp ==="
if [ -d "$LLAMA_CURRENT" ]; then
    ok "runtime: $LLAMA_CURRENT -> $(readlink -f "$LLAMA_CURRENT" 2>/dev/null)"
    for f in bin/llama-server bin/llama-cli lib/libggml-hexagon.so lib/libggml-htp-v73.so lib/libggml-base.so lib/libcdsprpc.so lib/libOpenCL.so; do
        if [ -e "$LLAMA_CURRENT/$f" ]; then
            ok "  $f"
        else
            fail "  нет $f (переустановите: scripts/install.sh или scripts/update-llama.sh b13024)"
        fi
    done
    if [ -x "$LLAMA_CURRENT/bin/llama-cli" ]; then
        VER="$(LD_LIBRARY_PATH="$LLAMA_CURRENT/lib" ADSP_LIBRARY_PATH="$LLAMA_CURRENT/lib" \
            "$LLAMA_CURRENT/bin/llama-cli" --version 2>/dev/null | head -1)"
        [ -n "$VER" ] && info "версия: $VER"
    fi
    LIBDIR="$LLAMA_CURRENT/lib"
else
    fail "runtime не установлен: нет $LLAMA_CURRENT (запустите scripts/install.sh)"
    LIBDIR=""
fi

echo
echo "=== Проба unsigned PD (FastRPC) ==="
if [ -n "$LIBDIR" ] && [ -f "$LIBDIR/libcdsprpc.so" ] && command -v python3 >/dev/null 2>&1; then
    PD_RC="$(LD_LIBRARY_PATH="$LIBDIR" python3 - <<'PY' 2>/dev/null
import ctypes
try:
    lib = ctypes.CDLL("libcdsprpc.so")
    class UnsignedModule(ctypes.Structure):
        _fields_ = [("domain", ctypes.c_int), ("enable", ctypes.c_int)]
    rsc = lib.remote_session_control
    rsc.argtypes = [ctypes.c_uint32, ctypes.c_void_p, ctypes.c_uint32]
    rsc.restype = ctypes.c_int
    u = UnsignedModule(3, 1)
    rc = rsc(2, ctypes.byref(u), ctypes.sizeof(u))  # DSPRPC_CONTROL_UNSIGNED_MODULE
    print("0x%08x" % (rc & 0xffffffff))
except Exception:
    print("error")
PY
)"
    case "$PD_RC" in
        0x00000000) ok "unsigned PD включается на CDSP (rc=$PD_RC)" ;;
        error)      warn "Не удалось выполнить пробу unsigned PD (ctypes/libcdsprpc)" ;;
        0x80000406) fail "unsigned PD: 0x80000406 (AEE_EUNABLETOLOAD) — проверьте ADSP_LIBRARY_PATH/прошивку" ;;
        *)          warn "unsigned PD вернул $PD_RC (на стоковой прошивке может быть ограничение)" ;;
    esac
else
    warn "Проба unsigned PD пропущена: нет runtime/lib/libcdsprpc.so или python3"
fi

echo
echo "=== Модель и батарея ==="
if [ -f "$NPU_MODEL" ]; then
    ok "модель: $NPU_MODEL ($(du -h "$NPU_MODEL" 2>/dev/null | awk '{print $1}'))"
else
    warn "модель не найдена: $NPU_MODEL (скачайте: scripts/fetch-model.sh qwen35-4b-q4_0)"
fi

if command -v termux-battery-status >/dev/null 2>&1; then
    TEMP="$(termux-battery-status 2>/dev/null | python3 -c 'import sys,json
try: print(json.load(sys.stdin).get("temperature",""))
except Exception: print("")' 2>/dev/null)"
    if [ -n "$TEMP" ]; then
        info "батарея: ${TEMP} °C"
        python3 -c "import sys; sys.exit(0 if float('$TEMP') < 40 else 1)" 2>/dev/null ||
            warn "батарея ≥40 °C — перед длинным prefill дайте телефону остыть"
    else
        warn "termux-battery-status не вернул температуру"
    fi
else
    warn "termux-battery-status не найден (pkg install termux-api) — термо-страж не будет работать"
fi

echo
if [ "$fails" -eq 0 ]; then
    echo "Итог: FAIL=0, WARN=$warns — критичных проблем не найдено."
    exit 0
else
    echo "Итог: FAIL=$fails, WARN=$warns — см. сообщения [ FAIL ] выше."
    exit 1
fi
