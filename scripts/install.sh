#!/data/data/com.termux/files/usr/bin/bash
# install.sh — установка Poco F6 NPU runner в Termux (без root).
#
# Что делает:
#   1) ставит зависимости Termux (curl, tar, python, termux-api) — если есть pkg;
#   2) скачивает официальный llama.cpp Snapdragon runtime (по умолчанию b13024)
#      в $NPU_HOME/llama-snap и копирует vendor-библиотеки;
#   3) кладёт скрипты в $NPU_HOME/bin и конфиг в $NPU_HOME/npu.env (не перезаписывает
#      существующий конфиг);
#   4) по желанию скачивает модель (--with-model).
#
# Использование:
#   install.sh                 установить runtime b13024 + скрипты
#   install.sh --with-model    то же + Qwen3.5-4B Q4_0 (~2.58 ГБ)
#   install.sh --build latest  поставить последний release llama.cpp
#   install.sh --no-deps       не вызывать pkg install
#   install.sh --skip-runtime  только скрипты/конфиг (runtime уже есть)
#   install.sh --help
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
NPU_HOME="${NPU_HOME:-$HOME/.poco-f6-npu}"
BUILD="b13024"
WITH_MODEL=0
NO_DEPS=0
SKIP_RUNTIME=0

usage() {
    sed -n '2,18p' "$0" | sed 's/^# \{0,1\}//'
}

while [ $# -gt 0 ]; do
    case "$1" in
        --with-model) WITH_MODEL=1 ;;
        --build)
            [ $# -ge 2 ] || { echo "install: нужен аргумент после --build" >&2; exit 2; }
            BUILD="$2"; shift
            ;;
        --no-deps) NO_DEPS=1 ;;
        --skip-runtime) SKIP_RUNTIME=1 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "install: неизвестный аргумент: $1" >&2; usage >&2; exit 2 ;;
    esac
    shift
done

say() { printf '\n== %s ==\n' "$*"; }

say "Проверка окружения"
case "${PREFIX:-}" in
    *com.termux*) echo "Termux: $PREFIX" ;;
    *) echo "ВНИМАНИЕ: это не Termux (PREFIX=${PREFIX:-не задан}). Скрипты рассчитаны на Termux/Android." >&2 ;;
esac

if [ "$NO_DEPS" != 1 ] && command -v pkg >/dev/null 2>&1; then
    echo "Установка зависимостей: curl tar python termux-api"
    pkg install -y curl tar python termux-api
else
    echo "Пропускаю pkg install (--no-deps или нет pkg)."
fi

for dep in curl tar python3; do
    if ! command -v "$dep" >/dev/null 2>&1; then
        echo "Ошибка: не найдено: $dep. Установите: pkg install curl tar python" >&2
        exit 1
    fi
done
if ! command -v termux-battery-status >/dev/null 2>&1; then
    echo "ВНИМАНИЕ: termux-battery-status не найден — термо-страж работать не будет (pkg install termux-api)." >&2
fi

mkdir -p "$NPU_HOME/bin" "$NPU_HOME/llama-snap"

say "Установка скриптов в $NPU_HOME/bin"
for s in start_npu.sh llama-env.sh thermal_guard.sh status_npu.sh check-device.sh fetch-model.sh update-llama.sh; do
    if [ -f "$SCRIPT_DIR/$s" ]; then
        cp -f "$SCRIPT_DIR/$s" "$NPU_HOME/bin/$s"
        chmod +x "$NPU_HOME/bin/$s"
        echo "  $s"
    else
        echo "ВНИМАНИЕ: в репозитории нет scripts/$s" >&2
    fi
done

if [ ! -f "$NPU_HOME/npu.env" ]; then
    if [ -f "$REPO_DIR/config/npu.env.example" ]; then
        cp "$REPO_DIR/config/npu.env.example" "$NPU_HOME/npu.env"
        echo "Создан конфиг: $NPU_HOME/npu.env"
    fi
else
    echo "Конфиг уже существует, не трогаю: $NPU_HOME/npu.env"
fi

if [ "$SKIP_RUNTIME" != 1 ]; then
    say "Установка llama.cpp Snapdragon runtime ($BUILD)"
    export NPU_HOME
    if [ "$BUILD" = "latest" ]; then
        bash "$SCRIPT_DIR/update-llama.sh"
    else
        bash "$SCRIPT_DIR/update-llama.sh" "$BUILD"
    fi
fi

say "Проверка runtime"
CURRENT="$NPU_HOME/llama-snap/current"
ok=1
for f in bin/llama-server lib/libggml-hexagon.so lib/libggml-htp-v73.so lib/libcdsprpc.so; do
    if [ -e "$CURRENT/$f" ]; then
        echo "  OK  $f"
    else
        echo "  НЕТ $f" >&2
        ok=0
    fi
done
if [ "$ok" != 1 ]; then
    echo "Runtime установлен не полностью. Повторите: $NPU_HOME/bin/update-llama.sh $BUILD" >&2
    exit 1
fi

if [ "$WITH_MODEL" = 1 ]; then
    say "Загрузка модели Qwen3.5-4B Q4_0"
    bash "$SCRIPT_DIR/fetch-model.sh" qwen35-4b-q4_0
fi

cat <<EOF

Готово.

  Скрипты:  $NPU_HOME/bin
  Конфиг:   $NPU_HOME/npu.env
  Runtime:  $NPU_HOME/llama-snap/current
  Логи:     $NPU_HOME/llama-server.log

Дальше:
  $NPU_HOME/bin/check-device.sh
  $NPU_HOME/bin/fetch-model.sh qwen35-4b-q4_0     # если модель ещё не скачана
  $NPU_HOME/bin/start_npu.sh
  curl -s http://127.0.0.1:8080/health
EOF

if [ "$NPU_HOME" != "$HOME/.poco-f6-npu" ]; then
    echo
    echo "Установка в нестандартный NPU_HOME=$NPU_HOME."
    echo "Добавьте в ~/.bashrc: export NPU_HOME=\"$NPU_HOME\""
fi
