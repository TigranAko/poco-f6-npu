#!/data/data/com.termux/files/usr/bin/bash
# tests/test_config.sh — значения по умолчанию и приоритет env в config/npu.env.example.
set -u

# shellcheck source=/dev/null
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

CONFIG="$REPO_DIR/config/npu.env.example"

clean_npu_env() {
    local v
    for v in $(compgen -v NPU_); do
        unset "$v"
    done
}

raw="$(
    clean_npu_env
    # shellcheck source=/dev/null
    . "$CONFIG"
    printf '%s\n' \
        "$NPU_HOME" \
        "$NPU_CTX" \
        "$NPU_PROFILE" \
        "$NPU_GUARD" \
        "$NPU_BATTERY_MAX" \
        "$NPU_BATTERY_RESUME" \
        "$NPU_HOST" \
        "$NPU_PORT" \
        "$NPU_START_TIMEOUT" \
        "$NPU_MODELS_DIR" \
        "$NPU_MODEL" \
        "$NPU_ALIAS" \
        "END"
)"
mapfile -t vals <<<"$raw"

assert_eq ".poco-f6-npu" "$(basename "${vals[0]}")" "NPU_HOME ends with .poco-f6-npu"
assert_eq "16384" "${vals[1]}" "NPU_CTX default"
assert_eq "eco" "${vals[2]}" "NPU_PROFILE default"
assert_eq "1" "${vals[3]}" "NPU_GUARD default"
assert_eq "40" "${vals[4]}" "NPU_BATTERY_MAX default"
assert_eq "38.5" "${vals[5]}" "NPU_BATTERY_RESUME default"
assert_eq "127.0.0.1" "${vals[6]}" "NPU_HOST default"
assert_eq "8080" "${vals[7]}" "NPU_PORT default"
assert_eq "180" "${vals[8]}" "NPU_START_TIMEOUT default"
assert_eq "$HOME/llms" "${vals[9]}" "NPU_MODELS_DIR default"
assert_eq "Qwen3.5-4B-Q4_0.gguf" "$(basename "${vals[10]}")" "NPU_MODEL ends with Qwen3.5-4B-Q4_0.gguf"
assert_eq "" "${vals[11]}" "NPU_ALIAS default empty"

override_raw="$(
    clean_npu_env
    NPU_CTX=8192
    NPU_PROFILE=burst
    # shellcheck source=/dev/null
    . "$CONFIG"
    printf '%s\n' "$NPU_CTX" "$NPU_PROFILE" "END"
)"
mapfile -t ov <<<"$override_raw"

assert_eq "8192" "${ov[0]}" "NPU_CTX env override preserved"
assert_eq "burst" "${ov[1]}" "NPU_PROFILE env override preserved"

finish_tests
