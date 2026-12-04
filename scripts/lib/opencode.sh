#!/usr/bin/env bash
# opencode.sh — the opencode carrier of init.sh (opencode V2 ignores CLAUDE.md:
# the `instructions` array of opencode.json is what it loads; --bundle covers
# AGENTS.md). Sourced unconditionally by init.sh.
#
# Globals expected from the caller (init.sh) at call time:
#   DIR WANT_OPENCODE
# Functions expected from the caller at call time:
#   say wanted_sources

# --- opencode carrier (opt-in: --opencode, then kept fresh on every run) ---
# opencode V2 loads AGENTS.md and the `instructions` array of opencode.json; it does NOT
# read CLAUDE.md (tested against v2.3.0: a marker in CLAUDE.md was invisible, the same
# marker in AGENTS.md and in `instructions` was loaded). --bundle covers the first,
# --opencode the second. The edit is textual so JSONC comments survive, and the result is
# parsed before writing; a timestamped backup is kept.
opencode_conf() {
  local f
  for f in "$DIR/opencode.jsonc" "$DIR/opencode.json"; do
    [ -f "$f" ] && { printf '%s\n' "$f"; return 0; }
  done
  return 1
}

opencode_opted_in() {
  local conf
  conf="$(opencode_conf)" || return 1
  grep -qF '.claude/context/' "$conf" 2>/dev/null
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

fill_opencode() { # tier
  local t="$1" conf f out
  conf="$(opencode_conf || true)"
  if [ -n "$conf" ]; then
    if [ "$WANT_OPENCODE" != 1 ] && ! opencode_opted_in; then return 0; fi
  else
    [ "$WANT_OPENCODE" = 1 ] || return 0
    conf="$DIR/opencode.json"
  fi
  command -v python3 >/dev/null 2>&1 || {
    echo "init.sh: --opencode needs python3 to edit JSONC safely" >&2
    return 0
  }
  local -a want=()
  while IFS= read -r f; do want+=("${f#"$DIR"/}"); done < <(wanted_sources "$t")
  if out="$(python3 - "$conf" "${want[@]}" <<'PY'
import json, os, re, shutil, sys, time

path, wanted = sys.argv[1], [w for w in sys.argv[2:] if w]
if not wanted:
    print("up to date")
    sys.exit(0)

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

exists = os.path.exists(path)
text = open(path, encoding="utf-8").read() if exists else ""
if not text.strip():
    text = '{\n  "$schema": "https://opencode.ai/config.json"\n}\n'
try:
    data = json.loads(strip_jsonc(text))
except Exception as e:
    print("invalid JSONC: %s" % e, file=sys.stderr)
    sys.exit(1)

cur = data.get("instructions")
if isinstance(cur, str):
    cur = [cur]
if cur is None:
    cur = []
if not isinstance(cur, list):
    print('"instructions" is not an array', file=sys.stderr)
    sys.exit(1)
missing = [w for w in wanted if w not in cur]
if not missing:
    print("up to date")
    sys.exit(0)

def multiline(values, indent):
    body = "".join("\n%s  %s," % (indent, json.dumps(v)) for v in values).rstrip(",")
    return "[" + body + "\n" + indent + "]"

m = re.search(r'"instructions"\s*:\s*\[', text)
if m:
    start = text.index("[", m.start())
    depth, i, end = 0, start, None
    while i < len(text):
        c = text[i]
        if c == '"':
            i += 1
            while i < len(text):
                if text[i] == "\\": i += 2; continue
                if text[i] == '"': break
                i += 1
        elif c == "[":
            depth += 1
        elif c == "]":
            depth -= 1
            if depth == 0:
                end = i
                break
        i += 1
    if end is None:
        print("unterminated instructions array", file=sys.stderr)
        sys.exit(1)
    line_start = text.rfind("\n", 0, m.start()) + 1
    indent = re.match(r"[ \t]*", text[line_start:]).group(0)
    new_text = text[:start] + multiline(cur + missing, indent) + text[end+1:]
else:
    brace = text.find("{")
    if brace < 0:
        print("no JSON object", file=sys.stderr)
        sys.exit(1)
    indent = "  "
    block = '\n%s"instructions": %s' % (indent, multiline(wanted, indent))
    rest = text[brace+1:]
    empty = strip_jsonc(text).strip() in ("{}", "{ }")
    new_text = text[:brace+1] + block + ("" if empty else ",") + rest

try:
    check = json.loads(strip_jsonc(new_text))
    got = check.get("instructions")
    if isinstance(got, str):
        got = [got]
    assert isinstance(got, list) and all(w in got for w in wanted)
except Exception as e:
    print("edit would produce invalid JSONC: %s" % e, file=sys.stderr)
    sys.exit(1)

if exists:
    shutil.copy2(path, "%s.bak-%s" % (path, time.strftime("%Y%m%d-%H%M%S")))
with open(path, "w", encoding="utf-8") as fh:
    fh.write(new_text)
print("updated %s (+%d)" % (os.path.basename(path), len(missing)))
PY
  )"; then
    [ "$out" = "up to date" ] || say "$out"
  else
    echo "init.sh: could not update ${conf##*/} (left untouched)" >&2
  fi
}
