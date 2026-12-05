#!/usr/bin/env bash
# check.sh — read-only validator for .claude/context/.
#
# The agent (model) creates and fills every file under .claude/context/; this
# script never does. It only reports: missing files for the tier, budget /
# placeholder / marker problems, broken memory pointers, CLAUDE.md imports, the
# TODO state, dead paths cited in prose and whether opencode can see the
# context. It creates, overwrites, deletes and moves nothing — not even the
# .claude/context/ directory.
#
# Usage: check.sh [--check] [--status] [--dir DIR] [--tier auto|1|2|3]
#                 [--lang auto|pt|en] [--quiet] [--json]
#
# --check is the default when no mode is given. The writing modes of init.sh
# (--merge, --gc, --dry-run, --migrate, --index, --bundle, --opencode) were
# removed: the agent creates the files, this script only validates.
set -euo pipefail
# A consumer that closes the pipe early (`| head`, `| grep -q`) used to kill the
# script with SIGPIPE (exit 141). Ignoring the signal turns those writes into
# plain EPIPE errors, which `say` swallows.
trap '' PIPE

TIER="auto"
DIR="."
LANG_OPT="${CONTEXTO_LANG:-auto}"
ASSUME="${CONTEXTO_ASSUME_MULTISESSAO:-}"
CHECK=0
STATUS=0
QUIET=0
JSON=0
ASSUME_YES=0

# Narration must never turn a finished report into a failure: a consumer that
# closes the pipe early makes the next write fail with EPIPE.
say() { echo "$@" 2>/dev/null || true; }

usage() {
  say "usage: check.sh [--check] [--status] [--dir DIR] [--tier auto|1|2|3] [--lang auto|pt|en] [--quiet] [--json]"
  say "  read-only: never creates, overwrites or deletes anything (the agent writes the files)"
  say "  --check  report missing files, budgets, markers, placeholder dates, memory pointers,"
  say "           imports, TODO state, prose paths and the opencode carrier; exits 1 on findings"
  say "           (default when no mode is passed)"
  say "  --status one-line health: tier, budgets, carriers, missing files (lighter than --check)"
  say "  --lang   labels language (default: auto from \$LANG, pt* → pt, else en)"
  say "  --tier   force the tier used by the checks (default: auto-detected)"
  say "  --quiet  with --check/--status: suppress header, one line on success"
  say "  --json   with --check/--status: one JSON object instead of prose"
}

while [ $# -gt 0 ]; do
  case "$1" in
    --tier|--dir|--lang)
      [ $# -ge 2 ] || { echo "check.sh: $1 needs a value" >&2; usage; exit 1; }
      case "$1" in
        --tier) TIER="$2" ;;
        --dir) DIR="$2" ;;
        --lang) LANG_OPT="$2" ;;
      esac
      shift 2 ;;
    --check) CHECK=1; shift ;;
    --status) STATUS=1; shift ;;
    --quiet) QUIET=1; shift ;;
    --json) JSON=1; shift ;;
    # Modes that wrote files are gone: the agent owns the writes now.
    --merge|--gc|--dry-run|--migrate|--index|--bundle|--opencode)
      echo "check.sh: $1 was removed — the agent creates files; this script only validates" >&2
      exit 1 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "check.sh: unknown arg: $1" >&2; usage; exit 1 ;;
  esac
done

case "$TIER" in
  auto|1|2|3) ;;
  *) echo "check.sh: invalid --tier '$TIER' (auto|1|2|3)" >&2; exit 1 ;;
esac
case "$LANG_OPT" in
  auto|pt|en) ;;
  *) echo "check.sh: invalid --lang '$LANG_OPT' (auto|pt|en)" >&2; exit 1 ;;
esac

# --check is the default when no mode is given.
if [ "$CHECK" = 0 ] && [ "$STATUS" = 0 ]; then CHECK=1; fi
if [ "$STATUS" = 1 ] && [ "$CHECK" = 1 ]; then
  echo "check.sh: --status and --check are mutually exclusive" >&2
  exit 1
fi
# Neither mode ever prompts: on a tier 1-2 tie it reports against the
# multi-session tier, exactly like the former `init.sh --check`/`--status`.
ASSUME_YES=1

resolve_lang() {
  case "$LANG_OPT" in
    pt|en) echo "$LANG_OPT"; return ;;
  esac
  case "${LANG:-en}" in
    pt*) echo "pt" ;;
    *) echo "en" ;;
  esac
}

LANG_N="$(resolve_lang)"
CTX="${CONTEXTO_DIR:-$DIR/.claude/context}"
TODAY="$(date +%F)"
# The read-only checks live in lib/check.sh; the opencode carrier helpers in
# lib/opencode.sh. Both are sourced relative to this file, so the whole scripts/
# directory must travel together (a partial copy without lib/ fails loudly).
LIBDIR="$(dirname "${BASH_SOURCE[0]}")/lib"
for _lib in opencode.sh check.sh; do
  [ -f "$LIBDIR/$_lib" ] || {
    echo "check.sh: missing $LIBDIR/$_lib — copy the whole scripts/ directory" >&2
    exit 1
  }
done
source "$LIBDIR/opencode.sh"
source "$LIBDIR/check.sh"

# The index block lives in MAP.md as `<!-- auto:start index -->`; --check only
# verifies that its markers are balanced (the freshness comparison was removed:
# the agent writes the block, there is no generator to diff against).
INDEX_START='<!-- auto:start index -->'
INDEX_END='<!-- auto:end index -->'

# The project's repo: DIR itself (or a worktree/subdir of one), else the only
# repo one level down — a plain folder wrapping the real repo.
GIT_ROOT=""
if command -v git >/dev/null 2>&1; then
  if git -C "$DIR" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    GIT_ROOT="$DIR"
  else
    shopt -s nullglob
    subs=("$DIR"/*/.git)
    shopt -u nullglob
    [ "${#subs[@]}" -eq 1 ] && GIT_ROOT="${subs[0]%/.git}"
  fi
fi

# Tool/agent/build dirs: hundreds of files that say nothing about project size.
SKIP_DIRS=(.git _bmad .agent .claude .wolf node_modules build .cxx __pycache__ .venv)

# Editor/script backups are noise: they would inflate the file count.
NOISE_RE='(^|/)[^/]*\.bak[^/]*$|(^|/)[^/]*\.orig$|(^|/)[^/]*~$'

nfiles() {
  local re d
  local -a prune=()
  re="(^|/)($(IFS='|'; echo "${SKIP_DIRS[*]}" | sed 's/\./\\./g'))/"
  if [ "$GIT_ROOT" = "$DIR" ]; then
    git -C "$DIR" ls-files 2>/dev/null | grep -cEv "($re)|($NOISE_RE)" || true
  else
    for d in "${SKIP_DIRS[@]}"; do prune+=(-name "$d" -o); done
    find "$DIR" \( "${prune[@]}" -false \) -prune -o -type f \
      ! -name '*.bak*' ! -name '*.orig' ! -name '*~' -print 2>/dev/null | wc -l
  fi
}

# Commits on 2+ distinct days: the work already spans sessions.
multi_day() {
  [ -n "$GIT_ROOT" ] || return 1
  [ "$(git -C "$GIT_ROOT" log -n 500 --format=%ad --date=short 2>/dev/null | sort -u | wc -l)" -ge 2 ]
}

is_monorepo() {
  # A subdirectory, not the bare name: an empty packages/ is not a monorepo.
  local d
  for d in "$DIR"/packages/*/ "$DIR"/apps/*/; do [ -d "$d" ] && return 0; done
  [ -f "$DIR/package.json" ] && grep -q '"workspaces"' "$DIR/package.json" 2>/dev/null && return 0
  [ -f "$DIR/pnpm-workspace.yaml" ] && return 0
  [ -f "$DIR/nx.json" ] && return 0
  [ -f "$DIR/turbo.json" ] && return 0
  if [ -f "$DIR/pyproject.toml" ]; then
    grep -q '\[tool.uv.workspace\]' "$DIR/pyproject.toml" 2>/dev/null && return 0
  fi
  [ -f "$DIR/Cargo.toml" ] && grep -q '\[workspace\]' "$DIR/Cargo.toml" 2>/dev/null && return 0
  return 1
}

# Read-only tier resolution (same rules as the former init.sh): explicit --tier wins, else
# monorepo/200+ files → 3, 20+ files → 2, and the 1-2 tie follows git duration
# or the multi-session default. It never writes and never prompts here (the
# caller always sets ASSUME_YES for --check/--status).
resolve_tier() {
  local t="$TIER" n mono=0
  is_monorepo && mono=1
  n="$(nfiles | tr -d ' ')"
  case "$t" in
    1|2|3) echo "$t"; return ;;
  esac
  if [ "$mono" = 1 ] || [ "${n:-0}" -gt 200 ]; then echo 3; return; fi
  if [ "${n:-0}" -ge 20 ]; then echo 2; return; fi
  if [ "$ASSUME" = "1" ]; then echo 2; return; fi
  if [ "$ASSUME" = "0" ]; then echo 1; return; fi
  if multi_day; then echo "git history spans 2+ days → multi-session" >&2; echo 2; return; fi
  [ "$QUIET" = 1 ] || echo "no TTY: tier 1-2 tie resolved to 2 (multi-session default); force one-shot with --tier 1 or CONTEXTO_ASSUME_MULTISESSAO=0" >&2
  echo 2
}

# The rewrite below drops every line between the start marker and its end marker.
# On an unbalanced file it would swallow the rest of the file silently, so the
# markers are checked first and a broken file is left untouched.
markers_balanced() { # file start end
  awk -v s="$2" -v e="$3" '
    index($0, s) { if (open) bad = 1; open = 1; next }
    index($0, e) { if (!open) bad = 1; open = 0; next }
    END { exit (open || bad) ? 1 : 0 }' "$1"
}

# Files the import policy loads for this tier, in load order (SKILL.md §4).
wanted_sources() { # tier
  local t="$1"
  printf '%s\n' "$CTX/MAP.md"
  if [ "$t" -ge 2 ]; then
    # One path per line: callers read this line by line.
    printf '%s\n' "$CTX/STATUS.md" "$CTX/LEARNINGS.md"
    grep -qE '^active:[[:space:]]*true' "$CTX/TODO.md" 2>/dev/null && printf '%s\n' "$CTX/TODO.md"
  fi
  [ -f "$CTX/WORKFLOW.md" ] && printf '%s\n' "$CTX/WORKFLOW.md"
  return 0
}

TIER_N="$(resolve_tier)"
[ "$QUIET" = 1 ] || [ "$JSON" = 1 ] || say "tier=$TIER_N lang=$LANG_N dir=$DIR"

# --- --check: read-only report; writes nothing, exits 1 when it finds something ---
# Overrides the library version: bundle and code-index freshness comparisons are
# gone (the agent writes those blocks; there is no generator left to diff
# against), and the opencode carrier is now judged by literal visibility of the
# imported paths.
check_mode() { # tier
  local t="$1" f base max n np tgt claude="$DIR/CLAUDE.md" agents="$DIR/AGENTS.md"
  [ "$QUIET" = 1 ] || [ "$JSON" = 1 ] || say "check: dir=$DIR tier=$t lang=$LANG_N"
  # 1. The files this tier calls for.
  while IFS= read -r f; do
    [ -f "$f" ] || check_fail "missing ${f##*/} — tier $t calls for it (create it from the skill's templates)"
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
      || check_fail "$base: unbalanced auto markers — fix the markers before editing the block"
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
  # 6. opencode carrier: V2 ignores CLAUDE.md, so the imports above never reach
  #    it. A project that shows opencode usage (config or .opencode/) is a hard
  #    failure; merely having the binary on PATH is a note. Visibility is now
  #    literal: the config's `instructions` must list the wanted paths, or
  #    AGENTS.md must contain them — no bundle marker required.
  local oc_conf oc_rc oc_hard=0 oc_soft=0 oc_visible=0 oc_instr=0 oc_agents=0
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
        # No python3: the removed --opencode flag used to write each path as a quoted JSON string,
        # so a literal grep is a safe fallback instead of a false "not visible".
        oc_instr=1
        for w in "${oc_want[@]}"; do
          grep -qF "\"$w\"" "$oc_conf" || oc_instr=0
        done
        if [ "$oc_instr" = 1 ]; then
          oc_visible=1
        else
          check_warn "opencode.json: cannot inspect instructions without python3 — verify them manually (or list the paths in AGENTS.md)"
        fi
      fi
    fi
    # AGENTS.md is a carrier when it literally lists every wanted path.
    if [ -f "$agents" ]; then
      oc_agents=1
      for w in "${oc_want[@]}"; do
        grep -qF "$w" "$agents" || { oc_agents=0; break; }
      done
      [ "$oc_agents" = 1 ] && oc_visible=1
    fi
    if [ "$oc_instr" = 1 ] && [ "$oc_agents" = 1 ]; then
      check_warn "opencode carriers duplicate .claude/context (AGENTS.md bundle + opencode.json instructions) — pick one"
    fi
    if [ "$oc_visible" != 1 ]; then
      if [ "$oc_hard" = 1 ]; then
        if [ -n "$oc_conf" ] && [ "${oc_rc:-0}" = 2 ]; then
          check_fail "opencode.json: instructions is missing files — add the context paths to its instructions"
        else
          check_fail "opencode will not see .claude/context (V2 ignores CLAUDE.md) — add the paths to opencode.json instructions or an AGENTS.md block"
        fi
      else
        check_note "opencode is installed but nothing carries .claude/context to it (V2 ignores CLAUDE.md) — add the paths to opencode.json instructions or an AGENTS.md block"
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
  local t="$1" f base max n agents="$DIR/AGENTS.md"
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
  #    Visibility is literal, like --check: instructions paths or AGENTS.md paths.
  local oc_conf oc_rc=0 oc_hard=0 oc_soft=0 oc_visible=0 oc_instr=0 oc_agents=0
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
    if [ -f "$agents" ]; then
      oc_agents=1
      for w in "${oc_want[@]}"; do
        grep -qF "$w" "$agents" || { oc_agents=0; break; }
      done
      [ "$oc_agents" = 1 ] && oc_visible=1
    fi
    if [ "$oc_instr" = 1 ] && [ "$oc_agents" = 1 ]; then
      carrier_note="opencode carriers duplicate .claude/context (AGENTS.md bundle + opencode.json instructions)"
    fi
    if [ "$oc_visible" != 1 ] && [ "$oc_hard" = 1 ]; then
      carrier_note="opencode will not see .claude/context (V2 ignores CLAUDE.md) — add the paths to opencode.json instructions or an AGENTS.md block"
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

# --- dispatch: only the read-only modes exist here ---
if [ "$CHECK" = 1 ]; then
  check_mode "$TIER_N" || exit 1
  exit 0
fi
status_mode "$TIER_N" || exit 1
exit 0
