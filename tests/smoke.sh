#!/data/data/com.termux/files/usr/bin/bash
# tests/smoke.sh — быстрая проверка репозитория без запуска сервера.
#   bash tests/smoke.sh
#
# SMOKE_LIVE=1 bash tests/smoke.sh
#   дополнительно поднимает llama-server на отдельном порту (SMOKE_PORT, по умолчанию
#   18080), проверяет /health и /v1/models и останавливает сервер.
#   Требует установленный runtime и модель; не запускается, если llama-server уже работает.
set -u

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_DIR" || exit 1
fails=0
pass() { printf '  ok   %s\n' "$*"; }
bad()  { printf '  FAIL %s\n' "$*"; fails=$((fails + 1)); }

echo "== bash -n =="
for f in scripts/*.sh tests/*.sh; do
    if bash -n "$f"; then pass "$f"; else bad "$f"; fi
done

echo "== shellcheck =="
if command -v shellcheck >/dev/null 2>&1; then
    if shellcheck -x scripts/*.sh tests/*.sh; then pass "shellcheck"; else bad "shellcheck"; fi
else
    echo "  skip shellcheck не установлен (pkg install shellcheck)"
fi

echo "== unit tests =="
if bash tests/run.sh; then pass "tests/run.sh"; else bad "tests/run.sh"; fi

echo "== --help / --list =="
if scripts/start_npu.sh --help | grep -q 'Использование:'; then pass "start_npu.sh --help"; else bad "start_npu.sh --help"; fi
if scripts/fetch-model.sh --list | grep -q 'qwen35-4b-q4_0'; then pass "fetch-model.sh --list"; else bad "fetch-model.sh --list"; fi
if scripts/fetch-model.sh --help >/dev/null; then pass "fetch-model.sh --help"; else bad "fetch-model.sh --help"; fi
if scripts/update-llama.sh --help | grep -q 'update-llama.sh'; then pass "update-llama.sh --help"; else bad "update-llama.sh --help"; fi
if scripts/install.sh --help | grep -q 'install.sh'; then pass "install.sh --help"; else bad "install.sh --help"; fi

echo "== --temps =="
if scripts/start_npu.sh --temps >/dev/null; then pass "start_npu.sh --temps"; else bad "start_npu.sh --temps"; fi

echo "== check-device (информационно) =="
if scripts/check-device.sh; then
    pass "check-device.sh"
else
    echo "  note check-device.sh вернул FAIL (ожидаемо вне Poco F6 / без runtime)"
fi

if [ "${SMOKE_LIVE:-0}" = "1" ]; then
    echo "== live: start / health / models / stop =="
    if pgrep -x llama-server >/dev/null 2>&1; then
        echo "  skip: llama-server уже запущен (остановите его перед live-тестом)"
    else
        PORT="${SMOKE_PORT:-18080}"
        TMP_HOME="${NPU_HOME:-$HOME/.poco-f6-npu}"
        SMOKE_LOG="$TMP_HOME/smoke-server.log"
        if NPU_PORT="$PORT" NPU_GUARD=0 NPU_LOG="$SMOKE_LOG" scripts/start_npu.sh; then
            pass "start_npu.sh (port $PORT)"
            if curl -sf --max-time 5 "http://127.0.0.1:$PORT/health" >/dev/null; then
                pass "/health"
            else
                bad "/health"
            fi
            if curl -sf --max-time 5 "http://127.0.0.1:$PORT/v1/models" | grep -q '"data"'; then
                pass "/v1/models"
            else
                bad "/v1/models"
            fi
            scripts/start_npu.sh --stop >/dev/null
            if pgrep -x llama-server >/dev/null 2>&1; then
                bad "llama-server не остановился"
            else
                pass "stop"
            fi
        else
            bad "start_npu.sh (port $PORT); см. $SMOKE_LOG"
        fi
    fi
fi

echo
if [ "$fails" -eq 0 ]; then
    echo "SMOKE OK"
    exit 0
else
    echo "SMOKE FAIL: $fails"
    exit 1
fi
