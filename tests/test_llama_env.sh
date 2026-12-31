#!/data/data/com.termux/files/usr/bin/bash
# tests/test_llama_env.sh — проверяет scripts/llama-env.sh в изолированном окружении.
set -u

# shellcheck source=/dev/null
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

LLAMA_ENV="$REPO_DIR/scripts/llama-env.sh"

clean_llama_env() {
    env -u NPU_HOME -u LLAMA_SNAP_ROOT -u LLAMA_CURRENT \
        -u LD_LIBRARY_PATH -u ADSP_LIBRARY_PATH \
        -u GGML_HEXAGON_NHMX -u GGML_HEXAGON_FA_SELECT \
        "$@"
}

field_of() {
    local key="$1" data="$2" line
    while IFS= read -r line; do
        case "$line" in
            "${key}="*)
                printf '%s' "${line#"${key}="}"
                return 0
                ;;
        esac
    done <<<"$data"
    return 1
}

tmp="$(make_temp_dir)"
body="$tmp/check_llama_env.sh"
cat >"$body" <<'EOF'
set -u
. "$1"
rc=$?
printf 'RC=%s\n' "$rc"
printf 'PATH=%s\n' "$PATH"
printf 'LD=%s\n' "${LD_LIBRARY_PATH:-}"
printf 'ADSP=%s\n' "${ADSP_LIBRARY_PATH:-}"
printf 'NHMX=%s\n' "${GGML_HEXAGON_NHMX:-}"
printf 'SNAP=%s\n' "${LLAMA_SNAP_ROOT:-}"
printf 'CUR=%s\n' "${LLAMA_CURRENT:-}"
child="$(bash -c 'printf "%s|%s|%s|%s|%s" "$LLAMA_CURRENT" "$ADSP_LIBRARY_PATH" "$GGML_HEXAGON_NHMX" "$LLAMA_SNAP_ROOT" "$LD_LIBRARY_PATH"')"
printf 'CHILD=%s\n' "$child"
exit "$rc"
EOF

# (a) missing current -> ошибка и ненулевой код возврата
home_missing="$tmp/home_missing"
out=""
rc=""
run_in out rc clean_llama_env NPU_HOME="$home_missing" bash "$body" "$LLAMA_ENV"
assert_ne "0" "$rc" "source fails when current is missing"
assert_contains "$out" "not found" "missing current error mentions not found"

# (b1) foreign env must not hijack; LD_LIBRARY_PATH with existing entries preserved
home1="$tmp/home1"
current1="$home1/llama-snap/current"
mkdir -p "$current1/bin" "$current1/lib"
run_in out rc clean_llama_env \
    NPU_HOME="$home1" \
    LLAMA_SNAP_ROOT="/foreign/snap" \
    LLAMA_CURRENT="/foreign/snap/current" \
    LD_LIBRARY_PATH="/foreign/lib:/other/lib" \
    ADSP_LIBRARY_PATH="/foreign/adsp:/bad" \
    GGML_HEXAGON_NHMX=1 \
    bash "$body" "$LLAMA_ENV"
assert_eq "0" "$rc" "source succeeds with existing current (foreign env)"
assert_eq "0" "$(field_of RC "$out")" "sourced script returned 0"
assert_eq "$current1/bin" "$(field_of PATH "$out" | cut -d: -f1)" "current/bin prepended to PATH"
ld1="$(field_of LD "$out")"
assert_eq "$current1/lib" "${ld1%%:*}" "current/lib prepended to LD_LIBRARY_PATH"
assert_contains "$ld1" "/foreign/lib:/other/lib" "existing LD_LIBRARY_PATH entries preserved"
adsp1="$(field_of ADSP "$out")"
assert_eq "$current1/lib" "$adsp1" "ADSP_LIBRARY_PATH is exactly current/lib"
assert_not_contains "$adsp1" ":" "ADSP_LIBRARY_PATH has no colon"
assert_eq "0" "$(field_of NHMX "$out")" "GGML_HEXAGON_NHMX set to 0"
assert_eq "$home1/llama-snap" "$(field_of SNAP "$out")" "LLAMA_SNAP_ROOT tied to NPU_HOME"
assert_eq "$current1" "$(field_of CUR "$out")" "LLAMA_CURRENT tied to NPU_HOME"
assert_eq "$current1|$current1/lib|0|$home1/llama-snap|$current1/lib:/foreign/lib:/other/lib" \
    "$(field_of CHILD "$out")" "env vars exported to child shell"

# (b2) clean env with LD_LIBRARY_PATH unset, under set -u
home2="$tmp/home2"
current2="$home2/llama-snap/current"
mkdir -p "$current2/bin" "$current2/lib"
run_in out rc clean_llama_env NPU_HOME="$home2" bash "$body" "$LLAMA_ENV"
assert_eq "0" "$rc" "source succeeds with clean env (LD_LIBRARY_PATH unset, set -u)"
assert_eq "0" "$(field_of RC "$out")" "sourced script returned 0 in clean env"
assert_eq "$current2/bin" "$(field_of PATH "$out" | cut -d: -f1)" "current/bin prepended to PATH in clean env"
assert_eq "$current2/lib" "$(field_of LD "$out")" "LD_LIBRARY_PATH is exactly current/lib in clean env"
assert_eq "$current2/lib" "$(field_of ADSP "$out")" "ADSP_LIBRARY_PATH is current/lib in clean env"
assert_not_contains "$(field_of ADSP "$out")" ":" "ADSP_LIBRARY_PATH has no colon in clean env"

finish_tests
