#!/data/data/com.termux/files/usr/bin/bash
# tests/test_check_device.sh — тесты scripts/check-device.sh с заглушками getprop/батареи.
set -u

# shellcheck source=/dev/null
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"
out=""
rc=0

TMP="$(make_temp_dir)" || { echo "не удалось создать temp dir" >&2; exit 1; }

STUB="$TMP/stub"
mkdir -p "$STUB"

cat > "$STUB/getprop" <<'STUB'
#!/bin/sh
case "$1" in
    ro.soc.model)             printf '%s\n' "${STUB_SOC:-SM8635}" ;;
    ro.soc.manufacturer)      printf '%s\n' "QTI" ;;
    ro.product.device)        printf '%s\n' "peridot" ;;
    ro.product.model)         printf '%s\n' "24069PC21G" ;;
    ro.board.platform)        printf '%s\n' "pineapple" ;;
    ro.build.version.release) printf '%s\n' "16" ;;
    *)                        printf '%s\n' "" ;;
esac
STUB

cat > "$STUB/termux-battery-status" <<'STUB'
#!/bin/sh
printf '%s\n' '{"temperature": 31.5}'
STUB

chmod +x "$STUB"/*

HOME_OK="$TMP/home_ok"
HOME_MISSING="$TMP/home_missing"
mkdir -p "$HOME_OK/llama-snap/current/bin" "$HOME_OK/llama-snap/current/lib" "$HOME_MISSING"

cat > "$HOME_OK/llama-snap/current/bin/llama-server" <<'STUB'
#!/bin/sh
exit 0
STUB
cat > "$HOME_OK/llama-snap/current/bin/llama-cli" <<'STUB'
#!/bin/sh
echo "version: test"
STUB
chmod +x "$HOME_OK/llama-snap/current/bin/llama-server" \
         "$HOME_OK/llama-snap/current/bin/llama-cli"
: > "$HOME_OK/llama-snap/current/lib/libggml-hexagon.so"
: > "$HOME_OK/llama-snap/current/lib/libggml-htp-v73.so"
: > "$HOME_OK/llama-snap/current/lib/libggml-base.so"
: > "$HOME_OK/llama-snap/current/lib/libcdsprpc.so"
: > "$HOME_OK/llama-snap/current/lib/libOpenCL.so"

ENV_FILE="$TMP/no.env"
MISSING_MODEL="$TMP/missing.gguf"

run_check() {
    local outvar="$1" rcvar="$2" home="$3"
    shift 3
    run_in "$outvar" "$rcvar" env \
        -u LD_LIBRARY_PATH \
        -u ADSP_LIBRARY_PATH \
        -u LLAMA_SNAP_ROOT \
        -u LLAMA_CURRENT \
        -u GGML_HEXAGON_NHMX \
        -u GGML_HEXAGON_POWER_MODE \
        -u GGML_HEXAGON_FA_SELECT \
        -u GGML_HEXAGON_OPLOWER \
        -u NPU_HOME \
        -u NPU_ENV_FILE \
        -u NPU_MODEL \
        -u NPU_MODELS_DIR \
        -u NPU_HOST \
        -u NPU_PORT \
        -u NPU_CTX \
        -u NPU_PROFILE \
        -u NPU_GUARD \
        -u NPU_BATTERY_MAX \
        -u NPU_BATTERY_RESUME \
        -u NPU_GUARD_INTERVAL \
        -u NPU_START_TIMEOUT \
        -u NPU_LOG \
        -u NPU_PIDFILE \
        -u NPU_GUARD_PIDFILE \
        -u NPU_GUARD_LOG \
        -u NPU_ALIAS \
        "PATH=$STUB:$PATH" \
        "NPU_HOME=$home" \
        "NPU_ENV_FILE=$ENV_FILE" \
        "NPU_MODEL=$MISSING_MODEL" \
        "$@" \
        bash "$REPO_DIR/scripts/check-device.sh"
}

# --- happy path with fake runtime ---
run_check out rc "$HOME_OK"
if [ -r /vendor/lib64/libcdsprpc.so ] && [ -e /vendor/etc/public.libraries.txt ]; then
    assert_eq 0 "$rc" "check-device exits 0 on phone with /vendor and fake runtime"
else
    assert_ne 0 "$rc" "check-device returns nonzero outside phone (no /vendor)"
fi
assert_contains "$out" "[ OK ]   SoC SM8635" "SM8635 reported OK"
assert_contains "$out" "[ OK ]   Кодовое имя peridot" "peridot reported OK"
assert_contains "$out" "=== Runtime llama.cpp ===" "runtime section present"
assert_contains "$out" "=== FastRPC / Hexagon ===" "FastRPC section present"
assert_contains "$out" "=== Проба unsigned PD" "unsigned PD section present"
assert_contains "$out" "31.5" "battery temperature printed"
assert_contains "$out" "[ OK ]   runtime:" "fake runtime directory reported OK"
assert_contains "$out" "[ OK ]     bin/llama-server" "fake llama-server reported OK"
assert_contains "$out" "[ OK ]     bin/llama-cli" "fake llama-cli reported OK"
assert_contains "$out" "[ OK ]     lib/libggml-hexagon.so" "fake libggml-hexagon reported OK"
assert_contains "$out" "version: test" "llama-cli version output shown"

# --- missing runtime ---
run_check out rc "$HOME_MISSING"
assert_eq 1 "$rc" "missing runtime exits 1"
assert_contains "$out" "[ FAIL ] runtime" "missing runtime reports FAIL mentioning runtime"

# --- non-SM8635 warns (exit code platform-dependent) ---
run_check out rc "$HOME_OK" STUB_SOC=SM8750
assert_contains "$out" "[ WARN ] SoC SM8750" "SM8750 reported as WARN"
assert_not_contains "$out" "[ OK ]   SoC SM8635" "SM8635 not reported OK for SM8750"

finish_tests
