#!/data/data/com.termux/files/usr/bin/bash
# llama-env.sh — окружение llama.cpp Snapdragon (Hexagon HTP) для Termux.
# Подключается через `. llama-env.sh` (или source).
#
# Экспортирует:
#   PATH              → $LLAMA_CURRENT/bin (llama-server, llama-cli, ...)
#   LD_LIBRARY_PATH   → $LLAMA_CURRENT/lib (libggml-*, vendor-библиотеки)
#   ADSP_LIBRARY_PATH → ровно один каталог $LLAMA_CURRENT/lib (без двоеточий!)
#   GGML_HEXAGON_NHMX=0 (HMX на Hexagon v73 даёт мусор, нужен путь HVX)
#
# Обновление runtime: перепривязать $LLAMA_SNAP_ROOT/current (update-llama.sh).

NPU_HOME="${NPU_HOME:-$HOME/.poco-f6-npu}"
# Runtime всегда привязан к NPU_HOME: чужие LLAMA_SNAP_ROOT/LLAMA_CURRENT из окружения
# (например, от старой установки) не должны подменять его. Для старого каталога задайте NPU_HOME.
LLAMA_SNAP_ROOT="$NPU_HOME/llama-snap"
LLAMA_CURRENT="$LLAMA_SNAP_ROOT/current"

export NPU_HOME LLAMA_SNAP_ROOT LLAMA_CURRENT

if [ ! -d "$LLAMA_CURRENT" ]; then
    echo "llama-env: $LLAMA_CURRENT not found (запустите install.sh или update-llama.sh)" >&2
    # shellcheck disable=SC2317
    return 1 2>/dev/null || exit 1
fi

case ":$PATH:" in
    *":$LLAMA_CURRENT/bin:"*) ;;
    *) export PATH="$LLAMA_CURRENT/bin:$PATH" ;;
esac

# LD_LIBRARY_PATH может содержать несколько каталогов; ADSP_LIBRARY_PATH — только один.
# ${LD_LIBRARY_PATH:-} — чтобы скрипт работал под `set -u`, когда переменная ещё не задана.
case ":${LD_LIBRARY_PATH:-}:" in
    *":$LLAMA_CURRENT/lib:"*) ;;
    *) export LD_LIBRARY_PATH="$LLAMA_CURRENT/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" ;;
esac
export ADSP_LIBRARY_PATH="$LLAMA_CURRENT/lib"

# Hexagon v73: HMX даёт некорректные результаты, используем HVX.
export GGML_HEXAGON_NHMX=0

# Не выставляйте GGML_HEXAGON_FA_SELECT=2 на v73: значение 2 предпочитает FP16 HMX.
# Значение 3 (W8A8 → FP16 → HVX → CPU) задаётся в start_npu.sh.
