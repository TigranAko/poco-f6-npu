#!/data/data/com.termux/files/usr/bin/bash
# tests/test_update_llama.sh — проверяет scripts/update-llama.sh без реальной сети.
set -u

# shellcheck source=/dev/null
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

UPDATE="$REPO_DIR/scripts/update-llama.sh"

clean_update_env() {
    env -u NPU_HOME -u NPU_ENV_FILE -u NPU_MODELS_DIR -u NPU_ALIAS \
        -u LLAMA_SNAP_ROOT -u LLAMA_CURRENT \
        -u LD_LIBRARY_PATH -u ADSP_LIBRARY_PATH \
        -u GGML_HEXAGON_NHMX -u GGML_HEXAGON_FA_SELECT \
        "$@"
}

tmp="$(make_temp_dir)"
noenv="$tmp/no.env"

# stub curl: handles -o, -H, --retry/--retry-delay and copies fixtures
stubbin="$tmp/stubbin"
mkdir -p "$stubbin"
cat >"$stubbin/curl" <<'EOF'
#!/bin/sh
log_args="$*"
out=""
while [ $# -gt 0 ]; do
    case "$1" in
        -o) out="$2"; shift 2 ;;
        -H|--retry|--retry-delay) shift 2 ;;
        *) shift ;;
    esac
done
if [ -n "${CURL_LOG:-}" ]; then
    printf '%s\n' "$log_args" >>"$CURL_LOG"
fi
if [ -z "$out" ]; then
    echo "stub curl: missing -o (args: $log_args)" >&2
    exit 64
fi
case "$out" in
    *.json)
        [ -n "${CURL_JSON_FIXTURE:-}" ] || { echo "stub curl: no json fixture" >&2; exit 65; }
        cp "$CURL_JSON_FIXTURE" "$out"
        ;;
    *)
        [ -n "${CURL_ARCHIVE_FIXTURE:-}" ] || { echo "stub curl: no archive fixture" >&2; exit 66; }
        cp "$CURL_ARCHIVE_FIXTURE" "$out"
        ;;
esac
EOF
chmod +x "$stubbin/curl"

json="$tmp/releases.json"
cat >"$json" <<'EOF'
[
  {
    "tag_name": "b13024",
    "assets": [
      {
        "name": "llama-b13024-bin-ubuntu-x64.zip",
        "browser_download_url": "https://example.invalid/llama-b13024-bin-ubuntu-x64.zip"
      },
      {
        "name": "llama-b13024-bin-android-arm64-snapdragon.tar.gz",
        "browser_download_url": "https://example.invalid/download/llama-b13024-bin-android-arm64-snapdragon.tar.gz"
      }
    ]
  }
]
EOF

# --help
out=""
rc=""
run_in out rc clean_update_env NPU_HOME="$tmp/home_help" NPU_ENV_FILE="$noenv" \
    bash "$UPDATE" --help
assert_eq "0" "$rc" "--help exits 0"
assert_contains "$out" "Использование" "--help prints usage"
assert_contains "$out" "update-llama.sh" "--help mentions script name"

# invalid arguments
run_in out rc clean_update_env NPU_HOME="$tmp/home_bad" NPU_ENV_FILE="$noenv" \
    bash "$UPDATE" --bogus
assert_ne "0" "$rc" "--bogus exits nonzero"
assert_contains "$out" "Неизвестный аргумент" "--bogus prints error"

run_in out rc clean_update_env NPU_HOME="$tmp/home_badtag" NPU_ENV_FILE="$noenv" \
    PATH="$stubbin:$PATH" CURL_JSON_FIXTURE="$json" CURL_ARCHIVE_FIXTURE="$tmp/missing" \
    bash "$UPDATE" "bad/tag"
assert_ne "0" "$rc" "tag containing / exits nonzero"
assert_contains "$out" "некорректный тег" "tag containing / prints error"

# --check
home_check="$tmp/home_check"
check_log="$tmp/check_curl.log"
run_in out rc clean_update_env NPU_HOME="$home_check" NPU_ENV_FILE="$noenv" \
    PATH="$stubbin:$PATH" CURL_JSON_FIXTURE="$json" \
    CURL_ARCHIVE_FIXTURE="$tmp/missing-archive" CURL_LOG="$check_log" \
    bash "$UPDATE" --check
assert_eq "0" "$rc" "--check exits 0"
assert_contains "$out" "latest: b13024" "--check prints latest tag"
assert_contains "$out" "asset:  llama-b13024-bin-android-arm64-snapdragon.tar.gz" "--check prints asset name"
assert_contains "$out" "url:    https://example.invalid/download/llama-b13024-bin-android-arm64-snapdragon.tar.gz" \
    "--check prints download url"
assert_file_exists "$check_log" "--check invoked stub curl"
assert_file_missing "$home_check/llama-snap/llama-b13024-bin-android-arm64-snapdragon.tar.gz" \
    "--check does not download archive"

# full install fixture archive
tar_src="$tmp/tarsrc"
dest_src="$tar_src/llama-b99999"
mkdir -p "$dest_src/bin" "$dest_src/lib"
cat >"$dest_src/bin/llama-cli" <<'EOF'
#!/bin/sh
if [ "${1:-}" = "--version" ]; then
    echo "llama-cli version b99999-stub"
else
    echo "llama-cli stub: expected --version" >&2
    exit 2
fi
EOF
chmod +x "$dest_src/bin/llama-cli"
cat >"$dest_src/bin/llama-server" <<'EOF'
#!/bin/sh
exit 0
EOF
chmod +x "$dest_src/bin/llama-server"
: >"$dest_src/lib/libggml-htp-v73.so"
archive="$tmp/llama-b99999-bin-android-arm64-snapdragon.tar.gz"
tar -czf "$archive" -C "$tar_src" llama-b99999

# full install (как после прошлой установки: current — симлинк на старый build)
home_inst="$tmp/home_install"
root="$home_inst/llama-snap"
mkdir -p "$root/llama-b00000/lib"
for lib in libOpenCL.so libcdsprpc.so libvmmem.so vendor.qti.hardware.dsp@1.0.so; do
    : >"$root/llama-b00000/lib/$lib"
done
ln -s llama-b00000 "$root/current"
inst_log="$tmp/inst_curl.log"
run_in out rc clean_update_env NPU_HOME="$home_inst" NPU_ENV_FILE="$noenv" \
    PATH="$stubbin:$PATH" CURL_JSON_FIXTURE="$json" \
    CURL_ARCHIVE_FIXTURE="$archive" CURL_LOG="$inst_log" \
    bash "$UPDATE" b99999
assert_eq "0" "$rc" "install b99999 exits 0"
assert_contains "$out" "Скачивание" "install mentions download"
assert_contains "$out" "Распаковка" "install mentions unpack"
assert_contains "$out" "Проверка b99999" "install runs version check"
assert_contains "$out" "llama-cli version b99999-stub" "llama-cli --version output shown"
assert_contains "$out" "current ->" "install prints current link"
if [ -L "$root/current" ]; then
    pass "current is a symlink"
else
    fail "current is a symlink (got: $(ls -ld "$root/current" 2>&1))"
fi
assert_eq "$root/llama-b99999" "$(readlink "$root/current" 2>/dev/null || true)" \
    "current symlink points to llama-b99999"
assert_file_exists "$root/llama-b99999/bin/llama-cli" "llama-cli installed"
assert_file_exists "$root/llama-b99999/bin/llama-server" "llama-server installed"
for lib in libOpenCL.so libcdsprpc.so libvmmem.so vendor.qti.hardware.dsp@1.0.so; do
    assert_file_exists "$root/llama-b99999/lib/$lib" "vendor library copied: $lib"
done
assert_file_missing "$root/llama-b99999-bin-android-arm64-snapdragon.tar.gz.part" \
    "no leftover archive .part"
assert_file_exists "$inst_log" "install invoked stub curl"

finish_tests
