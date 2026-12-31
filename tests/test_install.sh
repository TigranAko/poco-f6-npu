#!/data/data/com.termux/files/usr/bin/bash
# tests/test_install.sh — тесты scripts/install.sh (--skip-runtime --no-deps).
set -u

# shellcheck source=/dev/null
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"
out=""
rc=0

TMP="$(make_temp_dir)" || { echo "не удалось создать temp dir" >&2; exit 1; }

make_fake_runtime() {
    local home="$1"
    mkdir -p "$home/llama-snap/current/bin" "$home/llama-snap/current/lib"
    : > "$home/llama-snap/current/bin/llama-server"
    : > "$home/llama-snap/current/lib/libggml-hexagon.so"
    : > "$home/llama-snap/current/lib/libggml-htp-v73.so"
    : > "$home/llama-snap/current/lib/libcdsprpc.so"
}

# --- --help ---
run_in out rc env NPU_HOME="$TMP/help-home" \
    bash "$REPO_DIR/scripts/install.sh" --help
assert_eq 0 "$rc" "install --help exits 0"
assert_contains "$out" "install.sh" "install --help mentions install.sh"
assert_contains "$out" "--skip-runtime" "install --help mentions --skip-runtime"

# --- unknown argument ---
run_in out rc env NPU_HOME="$TMP/bad-home" \
    bash "$REPO_DIR/scripts/install.sh" --bogus-arg
assert_eq 2 "$rc" "install unknown arg exits 2"
assert_contains "$out" "неизвестный аргумент" "install unknown arg message"

# --- --skip-runtime --no-deps with fake runtime ---
HAPPY="$TMP/home"
make_fake_runtime "$HAPPY"
run_in out rc env NPU_HOME="$HAPPY" \
    bash "$REPO_DIR/scripts/install.sh" --skip-runtime --no-deps
assert_eq 0 "$rc" "install --skip-runtime --no-deps exits 0"
assert_contains "$out" "Готово" "install prints completion message"
for s in start_npu.sh llama-env.sh thermal_guard.sh status_npu.sh check-device.sh fetch-model.sh update-llama.sh; do
    assert_file_exists "$HAPPY/bin/$s" "script copied: $s"
done
if [ -x "$HAPPY/bin/start_npu.sh" ]; then
    pass "start_npu.sh is executable"
else
    fail "start_npu.sh is not executable: $HAPPY/bin/start_npu.sh"
fi
assert_file_exists "$HAPPY/npu.env" "npu.env created"
assert_eq "$(cat "$REPO_DIR/config/npu.env.example")" "$(cat "$HAPPY/npu.env")" \
    "npu.env matches config/npu.env.example"

# --- existing npu.env is preserved ---
CUSTOM_ENV="# CUSTOM_MARKER
NPU_CTX=1234"
printf '%s\n' "$CUSTOM_ENV" > "$HAPPY/npu.env"
run_in out rc env NPU_HOME="$HAPPY" \
    bash "$REPO_DIR/scripts/install.sh" --skip-runtime --no-deps
assert_eq 0 "$rc" "second install exits 0"
assert_contains "$out" "не трогаю" "second install reports config preserved"
assert_eq "$CUSTOM_ENV" "$(cat "$HAPPY/npu.env")" "custom npu.env content preserved"

# --- missing runtime fails ---
MISSING="$TMP/home_missing"
run_in out rc env NPU_HOME="$MISSING" \
    bash "$REPO_DIR/scripts/install.sh" --skip-runtime --no-deps
assert_ne 0 "$rc" "install without runtime exits nonzero"
assert_contains "$out" "Runtime установлен не полностью" "missing runtime reported"
assert_contains "$out" "НЕТ bin/llama-server" "missing llama-server reported"

finish_tests
