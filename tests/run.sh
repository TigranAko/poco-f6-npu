#!/data/data/com.termux/files/usr/bin/bash
# tests/run.sh — запуск всех модульных тестов tests/test_*.sh.
# Использование: bash tests/run.sh   (работает в Termux и в Linux CI)
set -u

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_DIR" || exit 1

shopt -s nullglob
tests=(tests/test_*.sh)
if [ "${#tests[@]}" -eq 0 ]; then
    echo "tests/run.sh: не найдено ни одного tests/test_*.sh" >&2
    exit 1
fi

total=0
failed=0
failed_names=()
for t in "${tests[@]}"; do
    printf '\n== %s ==\n' "$t"
    if bash "$t"; then
        total=$((total + 1))
    else
        total=$((total + 1))
        failed=$((failed + 1))
        failed_names+=("$t")
    fi
done

echo
if [ "$failed" -eq 0 ]; then
    echo "TEST RUN OK: $total files"
    exit 0
fi
echo "TEST RUN FAILED: $failed of $total files failed:" >&2
for t in "${failed_names[@]}"; do
    echo "  $t" >&2
done
exit 1
