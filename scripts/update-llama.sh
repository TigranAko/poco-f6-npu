#!/data/data/com.termux/files/usr/bin/bash
# update-llama.sh — скачать официальный llama.cpp для Android Snapdragon (arm64),
# скопировать vendor-библиотеки, проверить запуск и атомарно переключить
# $NPU_HOME/llama-snap/current на новый build.
#
# Использование:
#   update-llama.sh              # установить последний release
#   update-llama.sh --check      # показать последний release, ничего не скачивая
#   update-llama.sh b13024       # установить конкретный тег (проверенный build)
#   update-llama.sh --help
#
# Переменные:
#   NPU_HOME   каталог установки; runtime ставится в $NPU_HOME/llama-snap
#              (по умолчанию ~/.poco-f6-npu)
set -euo pipefail

NPU_HOME="${NPU_HOME:-$HOME/.poco-f6-npu}"
ROOT="$NPU_HOME/llama-snap"
API="https://api.github.com/repos/ggml-org/llama.cpp/releases?per_page=20"
TAG="${1:-}"
MODE="install"

case "$TAG" in
    --check) MODE="check"; TAG="" ;;
    -h|--help)
        sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'
        exit 0
        ;;
    --*) echo "Неизвестный аргумент: $TAG" >&2; exit 2 ;;
esac

for dep in curl tar python3; do
    if ! command -v "$dep" >/dev/null 2>&1; then
        echo "update-llama: не найдено: $dep (pkg install curl tar python)" >&2
        exit 1
    fi
done

mkdir -p "$ROOT"

latest_info() {
    local json
    json="$ROOT/.releases.$$.json"
    curl -fsSL -H 'Accept: application/vnd.github+json' \
        -H 'User-Agent: poco-f6-npu-updater' "$API" -o "$json"
    python3 - "$json" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as f:
    releases = json.load(f)

for release in releases:
    for asset in release.get("assets", []):
        name = asset.get("name", "")
        if name.endswith("-bin-android-arm64-snapdragon.tar.gz"):
            print(release["tag_name"], asset["browser_download_url"], name)
            raise SystemExit(0)

raise SystemExit("no Snapdragon release asset found")
PY
    rm -f "$json"
}

if [ "$MODE" = "check" ]; then
    read -r LATEST_TAG LATEST_URL LATEST_ASSET <<<"$(latest_info)"
    echo "latest: $LATEST_TAG"
    echo "asset:  $LATEST_ASSET"
    echo "url:    $LATEST_URL"
    exit 0
fi

if [ -n "$TAG" ]; then
    case "$TAG" in
        *[!A-Za-z0-9._-]*) echo "update-llama: некорректный тег: $TAG" >&2; exit 2 ;;
    esac
    ASSET="llama-${TAG}-bin-android-arm64-snapdragon.tar.gz"
    URL="https://github.com/ggml-org/llama.cpp/releases/download/${TAG}/${ASSET}"
else
    read -r TAG URL ASSET <<<"$(latest_info)"
fi

DEST="$ROOT/llama-$TAG"
ARCHIVE="$ROOT/$ASSET"

if [ ! -x "$DEST/bin/llama-server" ] || [ ! -x "$DEST/bin/llama-cli" ]; then
    if [ ! -f "$ARCHIVE" ]; then
        echo "Скачивание $ASSET ($TAG)"
        curl -fL --retry 3 --progress-bar -o "$ARCHIVE.part" "$URL"
        mv -f "$ARCHIVE.part" "$ARCHIVE"
    fi
    echo "Распаковка $ARCHIVE"
    tar -xzf "$ARCHIVE" -C "$ROOT"
fi

if [ ! -x "$DEST/bin/llama-server" ] || [ ! -x "$DEST/bin/llama-cli" ]; then
    echo "update-llama: после распаковки нет $DEST/bin/llama-server или llama-cli" >&2
    exit 1
fi

# Эти vendor-библиотеки не видны линкеру Termux — копируем в lib/ рядом с runtime.
# Берём из уже установленного current/lib или из /vendor/lib64 (на Poco F6 читается).
for lib in libOpenCL.so libcdsprpc.so libvmmem.so vendor.qti.hardware.dsp@1.0.so; do
    src="$ROOT/current/lib/$lib"
    [ -f "$src" ] || src="/vendor/lib64/$lib"
    if [ ! -f "$src" ]; then
        echo "update-llama: не найдена vendor-библиотека $lib (искали в current/lib и /vendor/lib64)" >&2
        exit 1
    fi
    if [ "$(readlink -f "$src")" != "$(readlink -f "$DEST/lib/$lib")" ]; then
        cp -f "$src" "$DEST/lib/$lib"
    fi
done

if [ ! -f "$DEST/lib/libggml-htp-v73.so" ]; then
    echo "update-llama: ВНИМАНИЕ: в $DEST/lib нет libggml-htp-v73.so — Hexagon v73 может не заработать" >&2
fi

echo "Проверка $TAG"
LD_LIBRARY_PATH="$DEST/lib" ADSP_LIBRARY_PATH="$DEST/lib" \
    "$DEST/bin/llama-cli" --version

ln -sfn "$DEST" "$ROOT/current"
echo "current -> $DEST"
