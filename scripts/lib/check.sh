#!/usr/bin/env bash
# check.sh — the read-only modes of init.sh (--check, --status, --dry-run).
# Sourced by init.sh (unconditionally: the functions here are only *called*
# from the --check/--status/--dry-run dispatch, and check_format also serves
# the normal scaffold path — sourcing always is simpler and near-free).
#
# Globals expected from the caller (init.sh) at call time:
#   DIR CTX LANG_N QUIET JSON MIGRATE
#   WANT_TODO WANT_BUNDLE WANT_INDEX WANT_OPENCODE
#   CHECK STATUS DRY_RUN (dispatch stays in init.sh)
# Functions expected from the caller (or lib/opencode.sh) at call time:
#   say markers_balanced wanted_sources bundle_body index_block
#   opencode_conf opencode_inspect
# Constants from the caller: BUNDLE_START BUNDLE_END INDEX_START INDEX_END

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

# Old format (no frontmatter, or no auto block where the template has one):
# nothing gets stamped or filled. Warn; --migrate wraps the manual text with
# what is missing — the template's frontmatter on top, its auto section at the end.
check_format() { # file template
  local f="$1" tpl="$2" fm=1 au=1 miss
  [ "$(head -n 1 "$f")" = "---" ] || fm=0
  if grep -q '<!-- auto:start -->' "$tpl" && ! grep -q '<!-- auto:start -->' "$f"; then au=0; fi
  [ "$fm$au" = 11 ] && return 0
  miss=""
  if [ "$fm" = 0 ]; then miss="frontmatter"; fi
  if [ "$au" = 0 ]; then miss="${miss:+$miss + }auto block"; fi
  if [ "$MIGRATE" != 1 ]; then
    echo "old format: ${f##*/} has no $miss — add it by hand or rerun with --migrate (keeps the text, backup in .bak)" >&2
    return 0
  fi
  cp "$f" "$f.bak"
  {
    if [ "$fm" = 0 ]; then awk 'NR == 1 && $0 != "---" { exit } { print } NR > 1 && $0 == "---" { exit }' "$tpl"; echo ""; fi
    cat "$f"
    if [ "$au" = 0 ]; then
      echo ""
      # The template's first section header is only inserted when the file does
      # not already have one: a MAP.md that kept its own "## Comandos" used to
      # come out of --migrate with the same title twice.
      awk '/^## / { h = $0 } /<!-- auto:start -->/ { print h; exit }' "$tpl" > "$f.hdr"
      if [ -s "$f.hdr" ] && ! grep -Fqx "$(cat "$f.hdr")" "$f"; then
        cat "$f.hdr"
      fi
      rm -f "$f.hdr"
      printf '\n<!-- auto:start -->\n<!-- auto:end -->\n'
    fi
  } > "$f.new"
  mv "$f.new" "$f"
  say "migrated ${f##*/}: added $miss (backup: ${f##*/}.bak)"
}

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

check_mode() { # tier
  local t="$1" f base max n np tgt claude="$DIR/CLAUDE.md" agents="$DIR/AGENTS.md" tmp
  [ "$QUIET" = 1 ] || [ "$JSON" = 1 ] || say "check: dir=$DIR tier=$t lang=$LANG_N"
  # 1. The files this tier calls for.
  while IFS= read -r f; do
    [ -f "$f" ] || check_fail "missing ${f##*/} — tier $t calls for it (run init.sh)"
  done < <(wanted_sources "$t")
  # 2. Budgets, auto markers, placeholder dates, index block.
  for f in "$CTX"/MAP.md "$CTX"/STATUS.md "$CTX"/TODO.md "$CTX"/LEARNINGS.md "$CTX"/BUGS.md "$CTX"/WORKFLOW.md; do
    [ -f "$f" ] || continue
    base="${f##*/}"
    case "$base" in
      STATUS.md|TODO.md|MAP.md) max=60 ;;
      LEARNINGS.md) max=100 ;;
      *) max=0 ;;
    esac
    markers_balanced "$f" "<!-- auto:start -->" "<!-- auto:end -->" \
      || check_fail "$base: unbalanced auto markers — init.sh will not touch it until fixed"
    if grep -qF "$INDEX_START" "$f"; then
      markers_balanced "$f" "$INDEX_START" "$INDEX_END" || check_fail "$base: unbalanced index block"
    fi
    grep -qE '^updated:[[:space:]]*(AAAA|YYYY)-MM-DD' "$f" \
      && check_fail "$base: updated: is still the template placeholder"
    if [ "$max" -gt 0 ]; then
      n="$(awk '/<!-- auto:start/{s=1} !s{n++} /<!-- auto:end/{s=0} END{print n+0}' "$f")"
      if [ "$n" -gt "$max" ]; then
        check_fail "$base: $n lines outside auto blocks, budget $max — summarize into 1 line or delete"
        budget_hint "$base" "$f"
      fi
    fi
  done
  # 3. A prose queue without an active TODO, and paths cited in manual prose
  #    (warn-only: an example path is not a defect).
  check_todo_queue "$t"
  check_prose_paths "$CTX/MAP.md"
  check_prose_paths "$CTX/STATUS.md"
  # 4. Long-term memory: every pointer resolves, the pointer list has its own budget, and
  #    the folder is never imported (recall is on demand, via index.sh).
  if [ -f "$CTX/LEARNINGS.md" ]; then
    np="$(grep -cE '^- \[[0-9]{4}-[0-9]{2}-[0-9]{2}\] \[[^]]*\] → memory/' "$CTX/LEARNINGS.md" || true)"
    [ "${np:-0}" -le 15 ] || check_fail "LEARNINGS.md: ${np} memory pointers, budget 15 — merge topics into fewer files"
    while IFS= read -r tgt; do
      [ -n "$tgt" ] || continue
      [ -f "$CTX/$tgt" ] || check_fail "LEARNINGS.md: pointer to $tgt, which does not exist"
    done < <(grep -oE '^- \[[0-9]{4}-[0-9]{2}-[0-9]{2}\] \[[^]]*\] → memory/[^[:space:]]+' "$CTX/LEARNINGS.md" | sed 's/.*→ //' || true)
  fi
  if [ -d "$CTX/memory" ]; then
    for f in "$CTX"/memory/*.md; do
      [ -f "$f" ] || continue
      base="memory/${f##*/}"
      grep -qE '^updated:[[:space:]]*(AAAA|YYYY)-MM-DD' "$f" \
        && check_fail "$base: updated: is still the template placeholder"
      if [ -f "$claude" ]; then
        grep -qF "@.claude/context/$base" "$claude" \
          && check_fail "CLAUDE.md imports $base, which is never imported (recall via index.sh)"
      fi
    done
  fi
  # 5. Imports against the policy.
  if [ -f "$claude" ]; then
    while IFS= read -r f; do
      grep -qF "@${f#"$DIR"/}" "$claude" || check_fail "CLAUDE.md is missing the import @${f#"$DIR"/}"
    done < <(wanted_sources "$t")
    if grep -qF '@.claude/context/TODO.md' "$claude" && ! grep -qE '^active:[[:space:]]*true' "$CTX/TODO.md" 2>/dev/null; then
      check_fail "CLAUDE.md imports TODO.md while active: false — drop that line"
    fi
    grep -qF '@.claude/context/BUGS.md' "$claude" \
      && check_fail "CLAUDE.md imports BUGS.md, which is never imported (grep the error text instead)"
  fi
  # 6. Bundle freshness — only when the block exists, since the bundle is opt-in.
  if [ -f "$agents" ] && grep -qF "$BUNDLE_START" "$agents"; then
    if markers_balanced "$agents" "$BUNDLE_START" "$BUNDLE_END"; then
      tmp="$(mktemp "${TMPDIR:-/tmp}/init.XXXXXX")"
      bundle_body "$t" > "$tmp"
      if ! awk -v s="$BUNDLE_START" -v e="$BUNDLE_END" \
        'index($0, s) { p = 1; next } index($0, e) { p = 0; next } p' "$agents" | diff -q - "$tmp" >/dev/null 2>&1; then
        check_fail "AGENTS.md: bundle is stale — run init.sh to refresh it"
      fi
      rm -f "$tmp"
    else
      check_fail "AGENTS.md: unbalanced bundle block"
    fi
  fi
  # 7. Index freshness — same idea: --check cannot regenerate it, but it can say whether
  # the block still matches what the code says today.
  if [ -f "$CTX/MAP.md" ] && grep -qF "$INDEX_START" "$CTX/MAP.md"; then
    tmp="$(mktemp "${TMPDIR:-/tmp}/init.XXXXXX")"
    index_block > "$tmp"
    if ! awk -v s="$INDEX_START" -v e="$INDEX_END" \
      'index($0, s) { p = 1; next } index($0, e) { p = 0; next } p' "$CTX/MAP.md" | diff -q - "$tmp" >/dev/null 2>&1; then
      check_fail "MAP.md: code index is stale — run init.sh to refresh it"
    fi
    rm -f "$tmp"
  fi
  # 8. opencode carrier: V2 ignores CLAUDE.md, so the imports above never reach it.
  #    A project that shows opencode usage (config or .opencode/) is a hard failure;
  #    merely having the binary on PATH is a note, so CI and other harnesses stay green.
  local oc_conf oc_rc oc_hard=0 oc_soft=0 oc_visible=0 oc_instr=0 oc_bundle=0
  local -a oc_want=()
  if [ -f "$DIR/opencode.json" ] || [ -f "$DIR/opencode.jsonc" ] || [ -d "$DIR/.opencode" ]; then
    oc_hard=1
  elif command -v opencode >/dev/null 2>&1 || command -v opencodeoc >/dev/null 2>&1; then
    oc_soft=1
  fi
  if [ "$oc_hard" = 1 ] || [ "$oc_soft" = 1 ]; then
    oc_conf="$(opencode_conf || true)"
    while IFS= read -r f; do oc_want+=("${f#"$DIR"/}"); done < <(wanted_sources "$t")
    if [ -n "$oc_conf" ]; then
      if command -v python3 >/dev/null 2>&1; then
        oc_rc=0
        opencode_inspect "$oc_conf" "${oc_want[@]}" >/dev/null 2>&1 || oc_rc=$?
        [ "$oc_rc" = 0 ] && { oc_instr=1; oc_visible=1; }
      else
        # No python3: --opencode writes each path as a quoted JSON string, so a
        # literal grep is a safe fallback instead of a false "not visible".
        oc_instr=1
        for w in "${oc_want[@]}"; do
          grep -qF "\"$w\"" "$oc_conf" || oc_instr=0
        done
        if [ "$oc_instr" = 1 ]; then
          oc_visible=1
        else
          check_warn "opencode.json: cannot inspect instructions without python3 — verify them manually (or use --bundle)"
        fi
      fi
    fi
    if [ -f "$agents" ] && grep -qF "$BUNDLE_START" "$agents"; then
      oc_bundle=1
      oc_visible=1
    fi
    if [ "$oc_instr" = 1 ] && [ "$oc_bundle" = 1 ]; then
      check_warn "opencode carriers duplicate .claude/context (AGENTS.md bundle + opencode.json instructions) — pick one"
    fi
    if [ "$oc_visible" != 1 ]; then
      if [ "$oc_hard" = 1 ]; then
        if [ -n "$oc_conf" ] && [ "${oc_rc:-0}" = 2 ]; then
          check_fail "opencode.json: instructions is missing files — run init.sh --opencode"
        else
          check_fail "opencode will not see .claude/context (V2 ignores CLAUDE.md) — run init.sh --opencode or --bundle"
        fi
      else
        check_note "opencode is installed but nothing carries .claude/context to it (V2 ignores CLAUDE.md) — run init.sh --opencode or --bundle"
      fi
    fi
  fi
  if [ "$t" -lt 2 ] && [ -f "$CTX/STATUS.md" ]; then
    check_note "STATUS.md exists but the detected tier is $t — pass --tier 2 to manage it"
  fi
  if [ "$JSON" = 1 ]; then
    json_report "$t"
    [ "$CHECK_BAD" = 0 ]
    return
  fi
  if [ "$CHECK_BAD" = 0 ]; then
    if [ "$QUIET" = 1 ]; then
      if [ "$CHECK_WARN" -gt 0 ]; then say "check: ok ($CHECK_WARN warnings)"; else say "check: ok"; fi
    elif [ "$CHECK_WARN" -gt 0 ]; then
      if [ "$CHECK_WARN" = 1 ]; then
        say "check: ok — nothing missing, stale, over budget or off-policy (1 warning)"
      else
        say "check: ok — nothing missing, stale, over budget or off-policy ($CHECK_WARN warnings)"
      fi
    else
      say "check: ok — nothing missing, stale, over budget or off-policy"
    fi
    return 0
  fi
  return 1
}

# --- --status: one-line health check (lighter than --check) ---
status_mode() { # tier
  local t="$1" f base max n
  [ "$QUIET" = 1 ] || [ "$JSON" = 1 ] || say "status: dir=$DIR tier=$t lang=$LANG_N"
  local missing=0 over=0 carrier_note=""

  # 1. Missing files for this tier.
  while IFS= read -r f; do
    if [ ! -f "$f" ]; then
      missing=$((missing + 1))
      [ "$JSON" != 1 ] && say "status: missing ${f##*/} — tier $t calls for it"
    fi
  done < <(wanted_sources "$t")

  # 2. Budgets (warn only, don't fail).
  for f in "$CTX"/MAP.md "$CTX"/STATUS.md "$CTX"/TODO.md "$CTX"/LEARNINGS.md "$CTX"/BUGS.md "$CTX"/WORKFLOW.md; do
    [ -f "$f" ] || continue
    base="${f##*/}"
    case "$base" in
      STATUS.md|TODO.md|MAP.md) max=60 ;;
      LEARNINGS.md) max=100 ;;
      *) max=0 ;;
    esac
    if [ "$max" -gt 0 ]; then
      n="$(awk '/<!-- auto:start/{s=1} !s{n++} /<!-- auto:end/{s=0} END{print n+0}' "$f")"
      if [ "$n" -gt "$max" ]; then
        over=$((over + 1))
        [ "$JSON" != 1 ] && say "status: $base over budget ($n/$max)"
      fi
    fi
  done

  # 3. opencode carrier (hard failure only if project has opencode config).
  local oc_conf oc_hard=0 oc_soft=0 oc_visible=0 oc_instr=0 oc_bundle=0
  local -a oc_want=()
  if [ -f "$DIR/opencode.json" ] || [ -f "$DIR/opencode.jsonc" ] || [ -d "$DIR/.opencode" ]; then
    oc_hard=1
  elif command -v opencode >/dev/null 2>&1 || command -v opencodeoc >/dev/null 2>&1; then
    oc_soft=1
  fi
  if [ "$oc_hard" = 1 ] || [ "$oc_soft" = 1 ]; then
    oc_conf="$(opencode_conf || true)"
    while IFS= read -r f; do oc_want+=("${f#"$DIR"/}"); done < <(wanted_sources "$t")
    if [ -n "$oc_conf" ]; then
      if command -v python3 >/dev/null 2>&1; then
        oc_rc=0
        opencode_inspect "$oc_conf" "${oc_want[@]}" >/dev/null 2>&1 || oc_rc=$?
        [ "$oc_rc" = 0 ] && { oc_instr=1; oc_visible=1; }
      else
        oc_instr=1
        for w in "${oc_want[@]}"; do
          grep -qF "\"$w\"" "$oc_conf" || oc_instr=0
        done
        if [ "$oc_instr" = 1 ]; then
          oc_visible=1
        else
          carrier_note="opencode.json: cannot inspect instructions without python3"
        fi
      fi
    fi
    if [ -f "$DIR/AGENTS.md" ] && grep -qF "$BUNDLE_START" "$DIR/AGENTS.md"; then
      oc_bundle=1
      oc_visible=1
    fi
    if [ "$oc_instr" = 1 ] && [ "$oc_bundle" = 1 ]; then
      carrier_note="opencode carriers duplicate .claude/context (AGENTS.md bundle + opencode.json instructions)"
    fi
    if [ "$oc_visible" != 1 ] && [ "$oc_hard" = 1 ]; then
      carrier_note="opencode will not see .claude/context (V2 ignores CLAUDE.md) — run init.sh --opencode or --bundle"
    fi
  fi

  if [ "$JSON" = 1 ]; then
    printf '{"ok":%s,"tier":"%s","dir":"%s","missing":%d,"over_budget":%d,"carrier_ok":%s,"carrier_note":"%s"}\n' \
      "$([ $missing -eq 0 ] && [ $over -eq 0 ] && [ -z "$carrier_note" ] && echo true || echo false)" \
      "$(printf '%s' "$t" | json_esc)" \
      "$(printf '%s' "$DIR" | json_esc)" \
      "$missing" "$over" \
      "$([ -z "$carrier_note" ] && echo true || echo false)" \
      "$(printf '%s' "$carrier_note" | json_esc)"
    [ $missing -eq 0 ] && [ $over -eq 0 ] && [ -z "$carrier_note" ]
    return
  fi

  if [ $missing -gt 0 ] || [ $over -gt 0 ] || [ -n "$carrier_note" ]; then
    [ -n "$carrier_note" ] && say "status: $carrier_note"
    return 1
  fi
  [ "$QUIET" = 1 ] && say "status: ok" || say "status: ok — tier $t, $missing missing, $over over budget, carrier ok"
  return 0
}

# --- --dry-run: same decisions as the scaffold, zero writes ---
dry_file() { # file tier
  local f="$1" t="$2" b old
  b="${f##*/}"
  if [ ! -f "$f" ]; then
    say "would create: $b"
    return 0
  fi
  old="$(awk '/^tier: / { print substr($0, 7); exit }' "$f")"
  if [ -n "$old" ] && [ "$old" != "$t" ]; then
    say "would update: $b (tier $old → $t)"
  else
    say "untouched: $b"
  fi
}

dry_run_plan() { # tier
  local t="$1" f conf b tmp rc agents="$DIR/AGENTS.md" map="$CTX/MAP.md"
  local -a args=()
  say "dry-run: dir=$DIR tier=$t lang=$LANG_N"
  while IFS= read -r f; do
    dry_file "$f" "$t"
  done < <(wanted_sources "$t")
  if [ "$t" -ge 2 ] && [ "$WANT_TODO" = 1 ] \
     && ! { [ -f "$CTX/TODO.md" ] && grep -qE '^active:[[:space:]]*true' "$CTX/TODO.md"; }; then
    dry_file "$CTX/TODO.md" "$t"
  fi
  if [ "$t" -ge 3 ]; then
    dry_file "$CTX/BUGS.md" "$t"   # WORKFLOW.md is never created blank
  fi

  # opencode carrier: same inspection the --check uses.
  if [ "$WANT_OPENCODE" = 1 ] || opencode_opted_in; then
    conf="$(opencode_conf || true)"
    if [ -z "$conf" ]; then
      say "would create: opencode.json (instructions)"
    elif command -v python3 >/dev/null 2>&1; then
      args=()
      while IFS= read -r f; do args+=("${f#"$DIR"/}"); done < <(wanted_sources "$t")
      rc=0
      opencode_inspect "$conf" "${args[@]}" >/dev/null 2>&1 || rc=$?
      b="${conf##*/}"
      if [ "$rc" = 0 ]; then
        say "untouched: $b"
      else
        say "would update: $b (instructions)"
      fi
    else
      say "would update: ${conf##*/} (instructions)"
    fi
  fi

  # Bundle: only when opted in or the block already exists, like fill_bundle.
  if [ "$WANT_BUNDLE" = 1 ] || { [ -f "$agents" ] && grep -qF "$BUNDLE_START" "$agents"; }; then
    if [ ! -f "$agents" ]; then
      say "would create: AGENTS.md (bundle)"
    elif ! grep -qF "$BUNDLE_START" "$agents" \
       || ! markers_balanced "$agents" "$BUNDLE_START" "$BUNDLE_END"; then
      say "would update: AGENTS.md (bundle)"
    else
      tmp="$(mktemp "${TMPDIR:-/tmp}/init.XXXXXX")"
      bundle_body "$t" > "$tmp"
      if awk -v s="$BUNDLE_START" -v e="$BUNDLE_END" \
        'index($0, s) { p = 1; next } index($0, e) { p = 0; next } p' "$agents" \
        | diff -q - "$tmp" >/dev/null 2>&1; then
        say "untouched: AGENTS.md"
      else
        say "would update: AGENTS.md (bundle)"
      fi
      rm -f "$tmp"
    fi
  fi

  # Code index: same comparison as --check.
  if [ "$WANT_INDEX" = 1 ] || { [ -f "$map" ] && grep -qF "$INDEX_START" "$map"; }; then
    if [ ! -f "$map" ] || ! grep -qF "$INDEX_START" "$map" \
       || ! markers_balanced "$map" "$INDEX_START" "$INDEX_END"; then
      say "would update: MAP.md (code index)"
    else
      tmp="$(mktemp "${TMPDIR:-/tmp}/init.XXXXXX")"
      index_block > "$tmp"
      if awk -v s="$INDEX_START" -v e="$INDEX_END" \
        'index($0, s) { p = 1; next } index($0, e) { p = 0; next } p' "$map" \
        | diff -q - "$tmp" >/dev/null 2>&1; then
        say "untouched: MAP.md (code index)"
      else
        say "would update: MAP.md (code index)"
      fi
      rm -f "$tmp"
    fi
  fi
}
