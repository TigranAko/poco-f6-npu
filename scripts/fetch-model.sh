#!/data/data/com.termux/files/usr/bin/bash
# fetch-model.sh — скачать проверенную GGUF-модель с HuggingFace и сверить sha256.
# Модели в репозиторий не входят.
#
# Использование:
#   fetch-model.sh --list
#   fetch-model.sh qwen35-4b-q4_0            # Qwen3.5-4B Q4_0 (рекомендуется, ~2.58 ГБ)
#   fetch-model.sh qwen35-2b-iq4_nl          # Qwen3.5-2B IQ4_NL (быстрая, ~1.21 ГБ)
#   fetch-model.sh --dir ~/llms qwen35-4b-q4_0
#   fetch-model.sh --sha256 <hex> https://host/model.gguf
#
# Опции:
#   --list            показать проверенные модели
#   --dir DIR         каталог моделей (по умолчанию $NPU_MODELS_DIR или ~/llms)
#   --sha256 HEX      ожидаемый sha256 для произвольного URL
#   --force           перекачать, если файл уже есть, но не совпал по sha256
#   -h, --help
set -u

NPU_HOME="${NPU_HOME:-$HOME/.poco-f6-npu}"
NPU_ENV_FILE="${NPU_ENV_FILE:-$NPU_HOME/npu.env}"
if [ -f "$NPU_ENV_FILE" ]; then
    # shellcheck disable=SC1090
    . "$NPU_ENV_FILE"
fi
DIR="${NPU_MODELS_DIR:-$HOME/llms}"

FORCE=0
EXPECT_SHA=""
SOURCE=""
LIST=0

usage() {
    sed -n '2,17p' "$0" | sed 's/^# \{0,1\}//'
}

die() { echo "fetch-model: $*" >&2; exit 1; }

while [ $# -gt 0 ]; do
    case "$1" in
        --list|-l) LIST=1 ;;
        --dir)
            [ $# -ge 2 ] || die "нужен аргумент после --dir"
            DIR="$2"; shift
            ;;
        --sha256)
            [ $# -ge 2 ] || die "нужен аргумент после --sha256"
            EXPECT_SHA="$2"; shift
            ;;
        --force|-f) FORCE=1 ;;
        -h|--help) usage; exit 0 ;;
        -*) die "неизвестная опция: $1" ;;
        *)
            [ -z "$SOURCE" ] || die "укажите только одну модель/URL"
            SOURCE="$1"
            ;;
    esac
    shift
done

# Проверенные модели: имя|файл|размер в байтах|sha256|URL
KNOWN_MODELS="
qwen35-4b-q4_0|Qwen3.5-4B-Q4_0.gguf|2583221408|298fcb5fe7a77ccc79745ae24751560c5ac56874caff4bb39b1f2055bd72b8bb|https://huggingface.co/unsloth/Qwen3.5-4B-GGUF/resolve/main/Qwen3.5-4B-Q4_0.gguf
qwen35-2b-iq4_nl|Qwen3.5-2B-IQ4_NL.gguf|1213300992|e430d87ebc5abbb269c2e2461f1a49b9c5dc79847c13c786dc3615d0b116c4ba|https://huggingface.co/unsloth/Qwen3.5-2B-GGUF/resolve/main/Qwen3.5-2B-IQ4_NL.gguf
"

if [ "$LIST" -eq 1 ]; then
    echo "Проверенные модели (Qwen3.5, лицензия Apache-2.0, кванты Unsloth):"
    printf '%s\n' "$KNOWN_MODELS" | while IFS='|' read -r name file size sha _url; do
        [ -n "$name" ] || continue
        printf '  %s\n    файл: %s\n    размер: %s ГБ (%s байт)\n    sha256: %s\n' \
            "$name" "$file" "$(awk -v s="$size" 'BEGIN{printf "%.2f", s/1000000000}')" "$size" "$sha"
    done
    echo
    echo "Скачать: fetch-model.sh <имя> [--dir КАТАЛОГ]"
    exit 0
fi

[ -n "$SOURCE" ] || { usage >&2; exit 2; }

FILE=""
SIZE=""
SHA="$EXPECT_SHA"
URL=""

# Поиск в списке проверенных моделей.
while IFS='|' read -r name file size known_sha known_url; do
    [ -n "$name" ] || continue
    if [ "$SOURCE" = "$name" ] || [ "$SOURCE" = "$file" ]; then
        FILE="$file"; SIZE="$size"
        [ -z "$SHA" ] || [ "$SHA" = "$known_sha" ] || die "--sha256 не совпадает с известной моделью $name"
        SHA="$known_sha"; URL="$known_url"
        break
    fi
done <<EOF
$KNOWN_MODELS
EOF

if [ -z "$URL" ]; then
    case "$SOURCE" in
        http://*|https://*)
            URL="$SOURCE"
            FILE="$(basename "${URL%%\?*}")"
            [ -n "$FILE" ] || die "не удалось определить имя файла из URL"
            [ -n "$SHA" ] || echo "fetch-model: ВНИМАНИЕ: для произвольного URL sha256 не задан — проверяется только размер загрузки" >&2
            ;;
        *)
            die "неизвестная модель: $SOURCE (см. --list)"
            ;;
    esac
fi

for dep in curl sha256sum; do
    command -v "$dep" >/dev/null 2>&1 || die "не найдено: $dep"
done

mkdir -p "$DIR" || die "не удалось создать каталог $DIR"
DEST="$DIR/$FILE"
PART="$DEST.part"

verify_file() {
    local f="$1"
    if [ -n "$SIZE" ]; then
        local actual
        actual="$(wc -c < "$f" | tr -d ' ')"
        if [ "$actual" != "$SIZE" ]; then
            echo "  размер не совпал: $actual, ожидалось $SIZE" >&2
            return 1
        fi
    fi
    if [ -n "$SHA" ]; then
        local actual_sha
        actual_sha="$(sha256sum "$f" | awk '{print $1}')"
        if [ "$actual_sha" != "$SHA" ]; then
            echo "  sha256 не совпал: $actual_sha, ожидалось $SHA" >&2
            return 1
        fi
    fi
    return 0
}

if [ -f "$DEST" ]; then
    if verify_file "$DEST"; then
        echo "Модель уже скачана и проверена: $DEST"
        exit 0
    fi
    if [ "$FORCE" != 1 ]; then
        die "файл $DEST есть, но не прошёл проверку. Перекачать: --force (или удалите файл вручную)"
    fi
    echo "Файл $DEST не прошёл проверку — перекачиваю (--force)."
fi

echo "Модель:  $FILE"
echo "URL:     $URL"
[ -n "$SIZE" ] && echo "Размер:  $SIZE байт"
[ -n "$SHA" ] && echo "sha256:  $SHA"
echo "Каталог: $DIR"

if [ -s "$PART" ]; then
    echo "Докачиваю $PART ..."
    curl -fL --retry 3 --retry-delay 2 -C - --progress-bar -o "$PART" "$URL" ||
        die "загрузка прервалась; повторите команду — .part будет докачан"
else
    curl -fL --retry 3 --retry-delay 2 --progress-bar -o "$PART" "$URL" ||
        die "не удалось скачать $URL"
fi

echo "Проверка sha256..."
if ! verify_file "$PART"; then
    die "проверка не пройдена; оставляю $PART для повторной попытки"
fi

mv -f "$PART" "$DEST"
echo "Готово: $DEST"
