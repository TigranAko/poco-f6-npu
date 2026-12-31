#!/data/data/com.termux/files/usr/bin/bash
# tests/test_fetch_model.sh — проверяет scripts/fetch-model.sh без реальной сети.
set -u

# shellcheck source=/dev/null
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

FETCH="$REPO_DIR/scripts/fetch-model.sh"

clean_fetch_env() {
    env -u NPU_HOME -u NPU_ENV_FILE -u NPU_MODELS_DIR -u NPU_MODEL -u NPU_ALIAS \
        -u NPU_CTX -u NPU_HOST -u NPU_PORT -u NPU_PROFILE -u NPU_GUARD \
        -u NPU_BATTERY_MAX -u NPU_BATTERY_RESUME -u NPU_GUARD_INTERVAL \
        -u NPU_START_TIMEOUT "$@"
}

tmp="$(make_temp_dir)"
home="$tmp/home"
noenv="$tmp/no.env"

# --list
out=""
rc=""
run_in out rc clean_fetch_env NPU_HOME="$home" NPU_ENV_FILE="$noenv" bash "$FETCH" --list
assert_eq "0" "$rc" "--list exits 0"
assert_contains "$out" "qwen35-4b-q4_0" "--list lists qwen35-4b-q4_0"
assert_contains "$out" "qwen35-2b-iq4_nl" "--list lists qwen35-2b-iq4_nl"
assert_contains "$out" "298fcb5fe7a77ccc79745ae24751560c5ac56874caff4bb39b1f2055bd72b8bb" \
    "--list shows sha256 for 4B"
assert_contains "$out" "e430d87ebc5abbb269c2e2461f1a49b9c5dc79847c13c786dc3615d0b116c4ba" \
    "--list shows sha256 for 2B"

# --help
run_in out rc clean_fetch_env NPU_HOME="$home" NPU_ENV_FILE="$noenv" bash "$FETCH" --help
assert_eq "0" "$rc" "--help exits 0"
assert_contains "$out" "fetch-model.sh" "--help prints usage"

# unknown model
run_in out rc clean_fetch_env NPU_HOME="$home" NPU_ENV_FILE="$noenv" bash "$FETCH" nope-model
assert_ne "0" "$rc" "unknown model exits nonzero"
assert_contains "$out" "неизвестная модель" "unknown model prints message"

# stub curl that must not be called for existing-file checks
nobin="$tmp/nobin"
mkdir -p "$nobin"
marker="$tmp/curl.called"
cat >"$nobin/curl" <<'EOF'
#!/bin/sh
: > "${CURL_MARKER:-/dev/null}"
exit 97
EOF
chmod +x "$nobin/curl"

models="$tmp/models"
mkdir -p "$models"
good="$models/tiny.gguf"
printf 'tiny-model-fixture\n' >"$good"
sha="$(sha256sum "$good" | awk '{print $1}')"

# existing file passes check: no network
run_in out rc clean_fetch_env NPU_HOME="$home" NPU_ENV_FILE="$noenv" \
    CURL_MARKER="$marker" PATH="$nobin:$PATH" \
    bash "$FETCH" --dir "$models" --sha256 "$sha" https://example.invalid/tiny.gguf
assert_eq "0" "$rc" "existing verified file exits 0"
assert_contains "$out" "уже скачана" "existing verified file prints уже скачана"
assert_file_missing "$marker" "existing verified file does not invoke curl"

# existing file fails check without --force
printf 'corrupted-content\n' >"$good"
run_in out rc clean_fetch_env NPU_HOME="$home" NPU_ENV_FILE="$noenv" \
    CURL_MARKER="$marker" PATH="$nobin:$PATH" \
    bash "$FETCH" --dir "$models" --sha256 "$sha" https://example.invalid/tiny.gguf
assert_ne "0" "$rc" "corrupted existing file without --force exits nonzero"
assert_contains "$out" "не прошёл проверку" "corrupted existing file prints message"
assert_file_missing "$marker" "corrupted existing file without --force does not invoke curl"

# download stub: parses -o and copies fixture
dlbin="$tmp/dlbin"
mkdir -p "$dlbin"
cat >"$dlbin/curl" <<'EOF'
#!/bin/sh
out=""
log_args="$*"
while [ $# -gt 0 ]; do
    case "$1" in
        -o) out="$2"; shift 2 ;;
        --retry|--retry-delay) shift 2 ;;
        -C) shift 2 ;;
        *) shift ;;
    esac
done
if [ -n "${CURL_LOG:-}" ]; then
    printf '%s\n' "$log_args" >>"$CURL_LOG"
fi
if [ -z "$out" ]; then
    echo "stub curl: missing -o ($log_args)" >&2
    exit 64
fi
cp "$CURL_FIXTURE" "$out"
EOF
chmod +x "$dlbin/curl"

fixture="$tmp/model-fixture.gguf"
payload='downloaded-model-payload'
printf '%s\n' "$payload" >"$fixture"
fixture_sha="$(sha256sum "$fixture" | awk '{print $1}')"
curllog="$tmp/curl.log"

# successful download
dl="$tmp/dl"
run_in out rc clean_fetch_env NPU_HOME="$home" NPU_ENV_FILE="$noenv" \
    PATH="$dlbin:$PATH" CURL_FIXTURE="$fixture" CURL_LOG="$curllog" \
    bash "$FETCH" --dir "$dl" --sha256 "$fixture_sha" https://example.invalid/model.gguf
assert_eq "0" "$rc" "download exits 0"
assert_file_exists "$dl/model.gguf" "download creates final model file"
assert_eq "$payload" "$(cat "$dl/model.gguf")" "downloaded file content matches fixture"
assert_contains "$out" "Готово" "download prints Готово"
assert_file_missing "$dl/model.gguf.part" "successful download leaves no .part"
assert_file_exists "$curllog" "download invoked stub curl"

# failed sha256 leaves .part
bad_dl="$tmp/dl_bad"
wrong_sha="0000000000000000000000000000000000000000000000000000000000000000"
run_in out rc clean_fetch_env NPU_HOME="$home" NPU_ENV_FILE="$noenv" \
    PATH="$dlbin:$PATH" CURL_FIXTURE="$fixture" \
    bash "$FETCH" --dir "$bad_dl" --sha256 "$wrong_sha" https://example.invalid/bad.gguf
assert_ne "0" "$rc" "sha256 mismatch exits nonzero"
assert_contains "$out" "проверка не пройдена" "sha256 mismatch prints message"
assert_file_missing "$bad_dl/bad.gguf" "sha256 mismatch does not create final file"
assert_file_exists "$bad_dl/bad.gguf.part" "sha256 mismatch leaves .part"

finish_tests
