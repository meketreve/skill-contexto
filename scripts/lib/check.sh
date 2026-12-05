#!/usr/bin/env bash
# check.sh — read-only helpers for the contexto validator (check.sh).
# Sourced by scripts/check.sh; the functions only read files and print.
#
# Globals expected from the caller (check.sh) at call time:
#   DIR CTX LANG_N QUIET JSON
# Functions expected from the caller at call time:
#   say markers_balanced wanted_sources
#   opencode_conf opencode_inspect
# Constants from the caller: INDEX_START INDEX_END

# --- --check: read-only report; writes nothing, exits 1 when it finds something ---
CHECK_BAD=0
CHECK_WARN=0
CHECK_MSGS=()   # "<kind>\t<text>", kept only for --json
json_esc() { sed -e 's/\\/\\\\/g' -e 's/"/\\"/g'; }
emit_check() { # kind(problem|warn|hint|note) text
  local prefix="check: "
  case "$1" in
    warn) prefix="check: warn: " ;;
    hint) prefix="check: hint: " ;;
    note) prefix="check: note: " ;;
  esac
  if [ "$JSON" = 1 ]; then
    CHECK_MSGS+=("$1"$'\t'"$2")
  else
    echo "$prefix$2" >&2
  fi
}
check_fail() { CHECK_BAD=$((CHECK_BAD + 1)); emit_check problem "$*"; }
check_warn() { CHECK_WARN=$((CHECK_WARN + 1)); emit_check warn "$*"; }
check_hint() { emit_check hint "$*"; }
check_note() { emit_check note "$*"; }

# Oldest manual lines by the date written in the text (ISO AAAA-MM-DD, or DD/MM
# keyed as 0000-MM-DD so it never competes with ISO). Only used to suggest a cut.
oldest_lines() { # file
  LC_ALL=C awk '
    NR == 1 && $0 == "---" { fm = 1; next }
    fm && $0 == "---" { fm = 0; next }
    fm { next }
    /<!-- auto:start/ { s = 1 }
    /<!-- auto:end/ { s = 0; next }
    s { next }
    {
      line = $0; key = ""
      if (match(line, /[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]/)) key = substr(line, RSTART, RLENGTH)
      else if (match(line, /[0-9][0-9]\/[0-9][0-9]/)) {
        d = substr(line, RSTART, RLENGTH)
        key = "0000-" substr(d, 4, 2) "-" substr(d, 1, 2)
      }
      if (key == "") next
      n++; k[n] = key; l[n] = line
    }
    END {
      for (i = 1; i <= n; i++)
        for (j = i + 1; j <= n; j++)
          if (k[j] < k[i]) {
            t = k[i]; k[i] = k[j]; k[j] = t
            t = l[i]; l[i] = l[j]; l[j] = t
          }
      m = n < 3 ? n : 3
      for (i = 1; i <= m; i++) {
        line = l[i]
        if (length(line) > 100) line = substr(line, 1, 100)
        if (i > 1) printf " | "
        printf "%s", line
      }
      if (m > 0) printf "\n"
    }' "$1"
}

budget_hint() { # base file
  local base="$1" f="$2" oldest max tag tab
  tab="$(printf '\t')"
  case "$base" in
    MAP.md|STATUS.md|TODO.md)
      oldest="$(oldest_lines "$f")"
      [ -n "$oldest" ] || oldest="(no dated lines)"
      check_hint "$base is over budget — oldest lines to cut: $oldest"
      ;;
    LEARNINGS.md)
      max="$(LC_ALL=C awk '
        NR == 1 && $0 == "---" { fm = 1; next }
        fm && $0 == "---" { fm = 0; next }
        fm { next }
        /<!-- auto:start/ { s = 1 }
        /<!-- auto:end/ { s = 0; next }
        s { next }
        match($0, /^- \[[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]\] \[/) {
          t = substr($0, RSTART + RLENGTH); sub(/\].*/, "", t); c[t]++
        }
        END {
          best = ""; b = 0
          for (t in c) if (c[t] > b) { b = c[t]; best = t }
          if (b >= 3) printf "%d\t%s\n", b, best
        }' "$f")"
      if [ -n "$max" ]; then
        tag="${max#*"$tab"}"
        max="${max%%"$tab"*}"
        check_hint "LEARNINGS.md: tag '$tag' has $max entries — promote it to .claude/context/memory/$tag.md and leave one pointer"
      fi
      ;;
  esac
}

# Warn-only, first version: a path cited in manual prose may be an example, so a
# dead link is reported but never changes the exit code.
#
# P0.1 — resolving a cited path, in order:
#   1. literal path from the repo root ($DIR; the same root when the project is
#      not a git repo). Only these get the 30+ days staleness rule — an example
#      path that literally exists is what "still the source?" is about;
#   2. literal path relative to the citing file's directory (.claude/context/);
#   3. by bare basename among the tracked files (`git ls-files '*/<name>'`, or
#      find to depth 3 outside git, skipping .git/node_modules). A `render.py`
#      cited in MAP.md that lives in cortes/render.py is real, not stale — a
#      hit here stays silent, no warning and no hint.
# Generic basenames (index.*, main.*, utils.*, README.*, package.json, Makefile)
# are SKIPPED at step 3: with several matches in a tree the reference is
# ambiguous, so a miss stays silent instead of warning about a name that may
# well exist somewhere the prose did not mean.
generic_basename() { # name
  case "$1" in
    index.*|main.*|utils.*|README.*|package.json|Makefile|makefile|GNUmakefile) return 0 ;;
  esac
  return 1
}

basename_resolves() { # name
  if [ -n "$GIT_ROOT" ]; then
    git -C "$GIT_ROOT" ls-files "*/$1" 2>/dev/null | grep -q . && return 0
  fi
  [ -d "$DIR" ] || return 1
  # prune the tool dirs first (find prints pruned dirs without -type f filtering,
  # and a bare `-o -print` would match "."), then look for the file itself.
  [ -n "$(cd "$DIR" && find . -maxdepth 3 \
    \( -path './.git' -o -path './node_modules' \) -prune \
    -o -type f -name "$1" -print -quit 2>/dev/null)" ]
}

check_prose_paths() { # file
  local file="$1" base="${1##*/}" dir="${1%/*}" path line target name
  local seen=" |" stale_seen=" |"
  [ -f "$file" ] || return 0
  [ "$dir" = "$file" ] && dir="."
  while IFS=$'\t' read -r path line; do
    [ -n "$path" ] || continue
    path="${path#./}"
    case "$path" in
      /*|~*|memory/*|*/memory/*|node_modules/*|.git/*) continue ;;
    esac
    case "$seen" in *"|$path|"*) continue ;; esac
    # Step 1: literal path from the repo root ($DIR).
    target="$DIR/$path"
    if [ -e "$target" ]; then
      seen="$seen$path|"
      case "$stale_seen" in *"|$path|"*) continue ;; esac
      if [ -n "$(find "$target" -mtime +30 -print -quit 2>/dev/null)" ]; then
        case "$line" in
          *fonte*|*tracker*|*atual*|*doc*|*source*|*current*)
            stale_seen="$stale_seen$path|"
            check_warn "$base cites $path, not modified in 30+ days — still the source?"
            ;;
        esac
      fi
      continue
    fi
    # Step 2: relative to the citing file's directory (.claude/context/).
    [ -e "$dir/$path" ] && { seen="$seen$path|"; continue; }
    # Step 3: a bare basename may live anywhere in the tree (tracked files).
    name="${path##*/}"
    if [ "$name" = "$path" ]; then
      # Generic basenames are ambiguous: stay silent on a miss (documented choice).
      if generic_basename "$name"; then seen="$seen$path|"; continue; fi
      if basename_resolves "$name"; then seen="$seen$path|"; continue; fi
    fi
    seen="$seen$path|"
    check_warn "$base cites $path, which does not exist — stale link?"
  done < <(LC_ALL=C awk '
    NR == 1 && $0 == "---" { fm = 1; next }
    fm && $0 == "---" { fm = 0; next }
    fm { next }
    /<!-- auto:start/ { s = 1 }
    /<!-- auto:end/ { s = 0; next }
    s { next }
    {
      line = $0
      gsub(/(https?|ftp):\/\/[^[:space:]]+/, " ", line)
      while (match(line, /(\.\/)?[~\/]?[A-Za-z0-9_.][A-Za-z0-9_.\/-]*\.(md|py|sh|jsonl|jsonc|json|ts|tsx|js|mjs|yml|yaml|toml|txt)/)) {
        m = substr(line, RSTART, RLENGTH)
        before = (RSTART > 1) ? substr(line, RSTART - 1, 1) : ""
        after = substr(line, RSTART + RLENGTH, 1)
        # Exact token only: "metricas.json" must not match inside "metricas.jsonl".
        if (before !~ /[A-Za-z0-9_.\/-]/ && after !~ /[A-Za-z0-9_.\/-]/) print m "\t" $0
        line = substr(line, RSTART + RLENGTH)
      }
    }' "$file")
}

# A prose queue in STATUS with no active TODO is a queue nobody reads; an
# inactive TODO with open items is worse (nobody will ever see them).
check_todo_queue() { # tier
  local t="$1" prose=0 open=0 active=0
  if [ -f "$CTX/STATUS.md" ]; then
    prose="$(LC_ALL=C awk '
      NR == 1 && $0 == "---" { fm = 1; next }
      fm && $0 == "---" { fm = 0; next }
      fm { next }
      /<!-- auto:start/ { s = 1 }
      /<!-- auto:end/ { s = 0; next }
      s { next }
      /^## / { insec = ($0 ~ /(Pendências|Bloqueios|Próxima fase|Pending|Blockers|Next phase)/); next }
      insec && /^[-*] / {
        item = $0; sub(/^[-*] /, "", item); gsub(/^[ \t]+|[ \t]+$/, "", item)
        if (item != "" && item != "-" && item != "*") n++
      }
      END { print n + 0 }' "$CTX/STATUS.md")"
  fi
  if [ -f "$CTX/TODO.md" ]; then
    grep -qE '^active:[[:space:]]*true' "$CTX/TODO.md" && active=1
    open="$(grep -cE '^- \[ \]' "$CTX/TODO.md" || true)"
    open="${open:-0}"
  fi
  if [ "$prose" -ge 3 ] && { [ ! -f "$CTX/TODO.md" ] || [ "$active" != 1 ]; }; then
    check_warn "STATUS.md has a prose queue ($prose items) but no active TODO.md — create/activate TODO.md or move the queue there"
  fi
  if [ -f "$CTX/TODO.md" ]; then
    if [ "$active" = 1 ] && [ "$open" -eq 0 ]; then
      check_warn "TODO.md is active: true but has no open items (- [ ]) — set active: false"
    elif [ "$active" != 1 ] && [ "$open" -gt 0 ]; then
      check_fail "TODO.md is active: false but has open items — activate it or drop them"
    fi
  fi
}

# One JSON object for a consumer that must not parse prose (plugin tool, CI job).
# Hand-rolled: the script cannot assume jq. `ok` mirrors the exit code.
json_report() { # tier
  local t="$1" first=1 item kind text
  printf '{"ok":%s,"tier":"%s","dir":"%s","problems":%d,"warnings":%d,"messages":[' \
    "$([ "$CHECK_BAD" = 0 ] && echo true || echo false)" \
    "$(printf '%s' "$t" | json_esc)" "$(printf '%s' "$DIR" | json_esc)" \
    "$CHECK_BAD" "$CHECK_WARN"
  for item in ${CHECK_MSGS+"${CHECK_MSGS[@]}"}; do
    kind="${item%%$'\t'*}"; text="${item#*$'\t'}"
    [ "$first" = 1 ] || printf ','
    first=0
    printf '{"kind":"%s","text":"%s"}' "$kind" "$(printf '%s' "$text" | json_esc)"
  done
  printf ']}\n'
}
