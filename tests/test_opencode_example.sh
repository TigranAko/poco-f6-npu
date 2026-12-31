#!/data/data/com.termux/files/usr/bin/bash
# tests/test_opencode_example.sh — проверка integrations/opencode/opencode.jsonc.example.
set -u

# shellcheck source=/dev/null
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"
pyout=""
pyrc=0

TMP="$(make_temp_dir)" || { echo "не удалось создать temp dir" >&2; exit 1; }

EXAMPLE="$REPO_DIR/integrations/opencode/opencode.jsonc.example"
REPORT="$TMP/report.txt"

run_in pyout pyrc python3 - "$EXAMPLE" <<'PY'
import json
import re
import sys

path = sys.argv[1]
with open(path, encoding="utf-8") as fh:
    raw = fh.read()

# Strip whole-line // comments, preserving JSON strings (no inline comments expected).
clean = "\n".join(
    "" if line.lstrip().startswith("//") else line
    for line in raw.splitlines()
)
try:
    cfg = json.loads(clean)
except Exception as exc:
    print("PARSE_ERROR=%s" % exc)
    sys.exit(1)


def get(obj, *keys, default=None):
    cur = obj
    for key in keys:
        if not isinstance(cur, dict) or key not in cur:
            return default
        cur = cur[key]
    return cur


def fmt(value):
    if value is True:
        return "true"
    if value is False:
        return "false"
    if value is None:
        return ""
    return str(value)


providers = cfg.get("providers", {})
print("HAS_LLAMACPP=" + ("yes" if isinstance(providers, dict) and "llamacpp" in providers else "no"))
prov = get(providers, "llamacpp", default={})
print("BASEURL=" + fmt(get(prov, "settings", "baseURL")))
print("DEFAULT_MODEL=" + fmt(cfg.get("model")))
print("CACHE_PROMPT=" + fmt(get(prov, "body", "cache_prompt")))

m4 = get(prov, "models", "qwen3.5-4b-base", default={})
print("M4_ID=" + fmt(get(m4, "modelID")))
print("M4_CTX=" + fmt(get(m4, "limit", "context")))
print("M4_INPUT=" + fmt(get(m4, "limit", "input")))
print("M4_OUTPUT=" + fmt(get(m4, "limit", "output")))
print("M4_TOOLS=" + fmt(get(m4, "capabilities", "tools")))
print("M4_REASONING=" + fmt(get(m4, "capabilities", "reasoning", "supported")))

m2 = get(prov, "models", "qwen35-2b-iq4nl", default={})
print("M2_ID=" + fmt(get(m2, "modelID")))
print("M2_TOOLS=" + fmt(get(m2, "capabilities", "tools")))
print("M2_REASONING=" + fmt(get(m2, "capabilities", "reasoning", "supported")))

secret_patterns = [
    r"sk-[A-Za-z0-9_-]{16,}",
    r"ghp_[A-Za-z0-9]{20,}",
    r"github_pat_[A-Za-z0-9_]{20,}",
    r"AKIA[0-9A-Z]{16}",
    r"AIza[0-9A-Za-z_-]{30,}",
    r"xox[baprs]-[A-Za-z0-9-]{10,}",
    r"-----BEGIN [A-Z ]*PRIVATE KEY-----",
]
found = [p for p in secret_patterns if re.search(p, raw)]
print("SECRETS=" + ("none" if not found else ",".join(found)))
PY

printf '%s\n' "$pyout" > "$REPORT"

val() {
    sed -n "s/^$1=//p" "$REPORT" | head -1
}

assert_eq 0 "$pyrc" "opencode.jsonc.example parses as JSONC"
assert_eq "yes" "$(val HAS_LLAMACPP)" "provider llamacpp exists"
assert_eq "http://127.0.0.1:8080/v1" "$(val BASEURL)" "llamacpp baseURL is local server"
assert_eq "llamacpp/qwen3.5-4b-base" "$(val DEFAULT_MODEL)" "default model is 4B"
assert_eq "Qwen3.5-4B" "$(val M4_ID)" "4B modelID matches server alias"
assert_eq "16384" "$(val M4_CTX)" "4B context limit is 16384"
assert_eq "12288" "$(val M4_INPUT)" "4B input limit is 12288"
assert_eq "4096" "$(val M4_OUTPUT)" "4B output limit is 4096"
assert_eq "qwen35-2b-iq4nl" "$(val M2_ID)" "2B modelID matches server alias"
assert_eq "true" "$(val M4_TOOLS)" "4B tools capability enabled"
assert_eq "false" "$(val M4_REASONING)" "4B reasoning disabled"
assert_eq "true" "$(val M2_TOOLS)" "2B tools capability enabled"
assert_eq "false" "$(val M2_REASONING)" "2B reasoning disabled"
assert_eq "true" "$(val CACHE_PROMPT)" "cache_prompt enabled"
assert_eq "none" "$(val SECRETS)" "no real secrets or tokens in example"

finish_tests
