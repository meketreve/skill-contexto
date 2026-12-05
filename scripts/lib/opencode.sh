#!/usr/bin/env bash
# opencode.sh — read-only opencode carrier helpers. opencode V2 ignores CLAUDE.md:
# the `instructions` array of opencode.json is what it loads; an AGENTS.md block
# covers the other carrier. Sourced by check.sh; it never writes.
#
# Globals expected from the caller at call time:
#   DIR

# --- locate the config file (read-only) ---
opencode_conf() {
  local f
  for f in "$DIR/opencode.jsonc" "$DIR/opencode.json"; do
    [ -f "$f" ] && { printf '%s\n' "$f"; return 0; }
  done
  return 1
}

# Entries of `instructions` that are missing, one per line.
# Exit: 0 complete, 1 no instructions key, 2 missing printed, 3 no file/unparsable.
opencode_inspect() { # file wanted...
  local conf="$1"; shift
  python3 - "$conf" "$@" <<'PY'
import json, os, re, sys

path, wanted = sys.argv[1], sys.argv[2:]
if not os.path.exists(path):
    sys.exit(3)
try:
    text = open(path, encoding="utf-8").read()
except OSError:
    sys.exit(3)

def strip_jsonc(s):
    out, i, n = [], 0, len(s)
    while i < n:
        c = s[i]
        if c == '"':
            j = i + 1
            while j < n:
                if s[j] == "\\": j += 2; continue
                if s[j] == '"': break
                j += 1
            out.append(s[i:j+1]); i = j + 1; continue
        if c == "/" and i + 1 < n and s[i+1] == "/":
            while i < n and s[i] != "\n": i += 1
            continue
        if c == "/" and i + 1 < n and s[i+1] == "*":
            i += 2
            while i + 1 < n and not (s[i] == "*" and s[i+1] == "/"): i += 1
            i += 2; continue
        out.append(c); i += 1
    return re.sub(r",(\s*[}\]])", r"\1", "".join(out))

try:
    data = json.loads(strip_jsonc(text))
except Exception:
    sys.exit(3)
if not isinstance(data, dict) or "instructions" not in data:
    sys.exit(1)
val = data["instructions"]
if isinstance(val, str):
    val = [val]
if not isinstance(val, list):
    sys.exit(1)
missing = [w for w in wanted if w not in val]
print("\n".join(missing))
sys.exit(2 if missing else 0)
PY
}
