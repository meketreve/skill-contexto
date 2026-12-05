#!/usr/bin/env bash
# smoke.sh — extractable smoke tests for the contexto skill.
# Runs everything when called with no args; accepts function names to run a
# subset (`./tests/smoke.sh launcher memory`) and --list to list them.
# Exit 1 on the first failing group; each group prints "PASS: <name>".
set -u

REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$REPO"

# Portable sed -i (GNU needs no arg, BSD needs an empty arg).
sed_inplace() {
  local expr="$1"; shift
  if sed --version >/dev/null 2>&1; then sed -i "$expr" "$@"; else sed -i '' "$expr" "$@"; fi
}
has_node() { command -v node >/dev/null 2>&1; }

# The skill has no scaffold script: the agent creates the files from templates.
# Tests build a tier-2 fixture by hand, exactly like the model does.
scaffold_fixture() { # dir tier
  local d="$1" tier="$2" f today
  today="$(date +%F)"
  mkdir -p "$d/.claude/context"
  for f in MAP.md STATUS.md LEARNINGS.md; do
    cp "templates.en/$f" "$d/.claude/context/$f"
    sed_inplace "s/^updated: .*/updated: $today/" "$d/.claude/context/$f"
    sed_inplace "s/^tier: .*/tier: $tier/" "$d/.claude/context/$f"
  done
  cat > "$d/CLAUDE.md" <<'EOF'
# Project rules

@.claude/context/MAP.md
@.claude/context/STATUS.md
@.claude/context/LEARNINGS.md
EOF
}

test_syntax() {
  bash -n scripts/check.sh && bash -n scripts/index.sh && bash -n scripts/hook.sh \
    && bash -n .githooks/pre-commit && bash -n scripts/contexto
}

test_launcher() {
  if ! has_node; then echo "SKIP: no node"; return 0; fi
  L=/tmp/smoke-launcher; rm -rf $L
  scaffold_fixture $L 2
  printf -- '- [2026-08-20] [net] [✓] heartbeat every 5 s\n' >> $L/.claude/context/LEARNINGS.md
  # on POSIX the launcher execs the script itself: same stdout, same exit code
  node scripts/win/ctx.mjs index.sh --dir $L heartbeat | grep -c 'LEARNINGS.md:.*heartbeat'
  node scripts/win/ctx.mjs check.sh --check --tier 2 --lang en --dir $L
  # a script's own failure becomes the launcher's exit code
  test "$(node scripts/win/ctx.mjs index.sh --dir /tmp/nope >/dev/null 2>&1; echo $?)" = 1
  test "$(node scripts/win/ctx.mjs missing.sh >/dev/null 2>&1; echo $?)" = 1
  test "$(node scripts/win/ctx.mjs >/dev/null 2>&1; echo $?)" = 1
  # Windows paths are translated only on Windows; on POSIX they are passed through
  node -e 'const {execFileSync}=require("child_process"); const out=execFileSync(process.execPath,["scripts/win/ctx.mjs","--help"],{encoding:"utf8"}); if(!out.includes("WSL")) process.exit(1)'
}

test_shellcheck() {
  if ! command -v shellcheck >/dev/null 2>&1; then echo "SKIP: no shellcheck"; return 0; fi
  shellcheck -S warning scripts/check.sh scripts/index.sh scripts/hook.sh .githooks/pre-commit
}

test_exec_bit() {
  test -x scripts/check.sh && test -x scripts/index.sh && test -x scripts/hook.sh \
    && test -x .githooks/pre-commit && test -x scripts/contexto
}

test_sync_checks() {
  diff <(ls templates | sort) <(ls templates.en | sort)
  diff <(tail -n +9 commands/context.md) <(tail -n +9 commands/contexto.md)
  grep -q '^updated:' templates/MAP.md && grep -q '^tier:' templates/MAP.md
  grep -q '^updated:' templates.en/MAP.md && grep -q '^tier:' templates.en/MAP.md
  grep -q 'active:' templates/TODO.md && grep -q 'active:' templates.en/TODO.md
  # every template's frontmatter closes on line 5 (the checked: \n--- bug shipped like this)
  for t in templates/*.md templates.en/*.md; do
    test "$(sed -n '1p' "$t")" = "---"
    test "$(sed -n '5p' "$t")" = "---"
  done
  ! grep -q 'MM-DD\\n' templates/*.md templates.en/*.md
}

test_index_sh() {
  D=/tmp/smoke-index; rm -rf "$D"
  scaffold_fixture "$D" 2
  L=$D/.claude/context/LEARNINGS.md
  printf -- '- [2026-08-20] [net] [✗] free the name on close — never fires on minimize\n' >> "$L"
  printf -- '- [2026-08-23] [net] [✓] app heartbeat every 5 s\n  frees the name — tested on tablet\n' >> "$L"
  ./scripts/index.sh --dir "$D" | grep -c "LEARNINGS.md — 2 entries"
  ./scripts/index.sh --dir "$D" | grep -c "(✓1 ✗1)"
  ./scripts/index.sh --dir "$D" -x | grep -c "on close"
  ! ./scripts/index.sh --dir "$D" -x | grep -c "heartbeat"
  ./scripts/index.sh --dir "$D" tablet | grep -c "LEARNINGS.md:.*heartbeat"
  printf -- '- [2026-08-25] [ui] the [✗] icon is red\n' >> "$L"     # ✗ in the text is no verdict
  test "$(./scripts/index.sh --dir "$D" -x | grep -c 2026-08)" = 1
}

test_index_filters() {
  D=/tmp/smoke-index-filters; rm -rf "$D"
  scaffold_fixture "$D" 2
  L=$D/.claude/context/LEARNINGS.md
  printf -- '- [2026-08-20] [net] [✗] free the name on close — never fires on minimize\n' >> "$L"
  printf -- '- [2026-08-23] [net] [✓] app heartbeat every 5 s\n  frees the name — tested on tablet\n' >> "$L"
  printf -- '- [2020-01-05] [decisão] old note about src/net.ts — consequence A\n' >> "$L"
  # --tag: accent + case fold, exact match (not substring)
  ./scripts/index.sh --dir "$D" --tag decisao | grep -c 2020-01-05
  ./scripts/index.sh --dir "$D" --tag NET -n 0 | grep -c 'net'
  ! ./scripts/index.sh --dir "$D" --tag net -n 0 | grep -c 2020-01-05
  # --since: lexical ISO compare, entries without date are excluded
  ./scripts/index.sh --dir "$D" --since 2026-01-01 | grep -c 2026-08-2
  ! ./scripts/index.sh --dir "$D" --since 2026-01-01 | grep -c 2020-01-05
  # --file: cited path in the entry text
  ./scripts/index.sh --dir "$D" --file 'src/net' | grep -c 2020-01-05
  # combined: filter -> -x -> cap
  ./scripts/index.sh --dir "$D" --tag net --since 2026-01-01 -x | grep -c 'on close'
  ! ./scripts/index.sh --dir "$D" --tag net --since 2026-01-01 -x | grep -c heartbeat
  # -n 1 prints the hit plus the overflow hint (two hits in range)
  test "$(./scripts/index.sh --dir "$D" --since 2026-08-01 -n 1 | wc -l | tr -d ' ')" = 2
  # --stats: text report + single JSON object (all keys present, python-validated)
  ./scripts/index.sh --dir "$D" --stats | grep -c 'stats: files='
  ./scripts/index.sh --dir "$D" --stats | grep -c 'stats: budget: LEARNINGS.md'
  ./scripts/index.sh --dir "$D" --stats | grep -c 'MAP.md n/a (not scanned)'
  ./scripts/index.sh --dir "$D" --stats --json | tail -1 \
    | python3 -c 'import json,sys; d=json.load(sys.stdin); assert all(k in d for k in ("files","entries","verdicts","tags","oldest","budget"))'
  # --full: no 160-byte cut (the default elides the middle with "… ")
  printf -- '- [2026-08-27] [long] %s\n' "$(printf 'x%.0s' $(seq 1 200))" >> "$L"
  ./scripts/index.sh --dir "$D" --tag long | grep -q '…'
  ! ./scripts/index.sh --dir "$D" --tag long --full | grep -q '…'
  # flag validation: missing arg / bad date -> usage + exit 1
  ( ./scripts/index.sh --dir "$D" --tag 2>/dev/null; test $? = 1 )
  ( ./scripts/index.sh --dir "$D" --file 2>/dev/null; test $? = 1 )
  ( ./scripts/index.sh --dir "$D" --since 2026-1-01 2>/dev/null; test $? = 1 )
}

test_memory() {
  M=/tmp/smoke-mem; rm -rf $M
  scaffold_fixture "$M" 2
  C=$M/.claude/context
  mkdir -p $C/memory
  printf -- '---\nupdated: 2026-09-01\n---\n\n# net\n\n- [2026-09-01] [net] [✗] free the name on close — never fires on minimize\n- [2026-09-02] [net] [✓] heartbeat every 5 s in src/net.ts frees it\n' > $C/memory/net.md
  printf -- '- [2026-09-03] [net] → memory/net.md — 2 entries: socket lifecycle\n' >> $C/LEARNINGS.md
  # recall reaches the cold tier; -x still filters by verdict
  ./scripts/index.sh --dir $M | grep -c 'net.md — 2 entries'
  ./scripts/index.sh --dir $M -x | grep -c 'on close'
  ./scripts/index.sh --dir $M heartbeat | grep -c 'memory/net.md'
  ./scripts/check.sh --check --tier 2 --lang en --dir $M
  # a pointer whose file vanished is caught
  mv $C/memory/net.md $C/memory/net2.md
  ( ./scripts/check.sh --check --tier 2 --lang en --dir $M 2>&1 || true ) | grep -c 'does not exist'
  mv $C/memory/net2.md $C/memory/net.md
  # the cold folder is never imported
  echo '@.claude/context/memory/net.md' >> $M/CLAUDE.md
  ( ./scripts/check.sh --check --tier 2 --lang en --dir $M 2>&1 || true ) | grep -c 'never imported'
  sed_inplace '\|@.claude/context/memory/net.md|d' $M/CLAUDE.md
  # the pointer list has its own budget
  for i in $(seq 1 16); do printf -- "- [2026-09-04] [t$i] → memory/net.md — x\n" >> $C/LEARNINGS.md; done
  ( ./scripts/check.sh --check --tier 2 --lang en --dir $M 2>&1 || true ) | grep -c 'pointers, budget 15'
  # a memory file still on the placeholder date is caught
  printf -- '---\nupdated: YYYY-MM-DD\n---\n\n- [2026-09-05] [x] fato\n' > $C/memory/old.md
  ( ./scripts/check.sh --check --tier 2 --lang en --dir $M 2>&1 || true ) | grep -c 'memory/old.md: updated: is still the template placeholder'
}

test_hooks() {
  # Fresh fixture: this group asserts on the exact memory state below.
  test_memory
  M=/tmp/smoke-mem
  # A stale marker from an earlier local run would silence the recall assertions.
  rm -f "${TMPDIR:-/tmp}"/contexto-recall-*  # PreCompact: plain stdout (instructions for the summary), never JSON
  printf '{"session_id":"ci","cwd":"%s","hook_event_name":"PreCompact","trigger":"auto"}' "$M" | ./scripts/hook.sh | grep -c 'VERBATIM'
  ! printf '{"cwd":"%s","hook_event_name":"PreCompact"}' "$M" | ./scripts/hook.sh | grep -c hookSpecificOutput
  # after compaction: ask for the unwritten and hand back the memory TOC
  printf '{"session_id":"ci","cwd":"%s","hook_event_name":"SessionStart","source":"compact"}' "$M" | ./scripts/hook.sh | grep -c 'Compaction just ran'
  printf '{"cwd":"%s","hook_event_name":"SessionStart","source":"compact"}' "$M" | ./scripts/hook.sh | grep -c 'net.md — 2 entries'
  test -z "$(printf '{"cwd":"%s","hook_event_name":"SessionStart","source":"startup"}' "$M" | ./scripts/hook.sh)"
  # subagent: own marker (no inheritance), and a once-only stop reminder
  j2() { printf '{"session_id":"ci","agent_id":"%s","cwd":"%s","hook_event_name":"%s","tool_input":{"file_path":"%s"}}' "$1" "$M" "$2" "$3"; }
  j2 a1 PreToolUse "$M/src/net.ts" | ./scripts/hook.sh | grep -c 'src/net.ts'
  test -z "$(j2 a1 PreToolUse "$M/src/net.ts" | ./scripts/hook.sh)"          # once per agent
  j2 a2 PreToolUse "$M/src/net.ts" | ./scripts/hook.sh | grep -c 'src/net.ts' # another agent still gets it
  j2 a2 SubagentStop "" | ./scripts/hook.sh | grep -c 'Before you finish'
  test -z "$(j2 a2 SubagentStop "" | ./scripts/hook.sh)"                     # once per agent
  j2 a3 SubagentStop "" | ./scripts/hook.sh | grep -c 'Before you finish'    # read-only agent is reminded too (P0.3)
}

test_hook_sh() {
  D=/tmp/smoke-hook-sh; rm -rf "$D"
  scaffold_fixture "$D" 2
  # The recall marker is "once per file per session" in the scratchpad; a stale
  # one from an earlier local run would silence the first assertion below.
  rm -f "${TMPDIR:-/tmp}"/contexto-recall-*
  printf -- '- [2026-08-24] [net] the "socket" lives in src/net.ts\n' >> $D/.claude/context/LEARNINGS.md
  j() { printf '{"session_id":"ci","cwd":"%s","scratchpad_dir":"/tmp","hook_event_name":"%s","tool_input":{"file_path":"%s"}}' "$D" "$1" "$2"; }
  j PreToolUse $D/src/net.ts | ./scripts/hook.sh | python3 -c 'import json,sys; assert "src/net.ts" in json.load(sys.stdin)["hookSpecificOutput"]["additionalContext"]'
  test -z "$(j PreToolUse $D/src/net.ts | ./scripts/hook.sh)"      # once per session
  test -z "$(j PreToolUse $D/src/other.ts | ./scripts/hook.sh)"    # nothing cites it
  test -z "$(j PostToolUse $D/.claude/context/STATUS.md | ./scripts/hook.sh)"  # under budget
  seq 80 >> $D/.claude/context/STATUS.md
  j PostToolUse $D/.claude/context/STATUS.md | ./scripts/hook.sh | grep -c "budget 60"
  echo 'not json' | ./scripts/hook.sh
}

test_check_readonly() {
  F=/tmp/smoke-check-ro; rm -rf $F
  scaffold_fixture "$F" 2
  ./scripts/check.sh --check --tier 2 --lang en --dir $F
  # a broken frontmatter date is a finding, not a rewrite
  sed_inplace 's/^updated: .*/updated: YYYY-MM-DD/' $F/.claude/context/STATUS.md
  test "$(./scripts/check.sh --check --tier 2 --lang en --dir $F >/dev/null 2>&1; echo $?)" = 1
  # a removed writing mode fails and leaves every byte alone
  before="$(cd $F && find . -type f -exec cksum {} + | sort)"
  test "$(./scripts/check.sh --gc --dir $F >/dev/null 2>&1; echo $?)" = 1
  after="$(cd $F && find . -type f -exec cksum {} + | sort)"
  test "$before" = "$after"
  # --status is the light read-only path and ignores the placeholder date
  ./scripts/check.sh --status --tier 2 --lang en --dir $F >/dev/null
}

test_check_missing() {
  D=/tmp/smoke-check-missing; rm -rf $D; mkdir -p $D
  out="$(./scripts/check.sh --check --tier 1 --dir $D 2>&1 || true)"
  printf '%s\n' "$out" | grep -q 'missing MAP.md'
  test "$(./scripts/check.sh --check --tier 1 --dir $D >/dev/null 2>&1; echo $?)" = 1
}

# The skill is installed by copying the directory: check.sh must resolve its
# lib/ relative to its own path, from any cwd, and the copy must identify itself.
test_installed_copy() {
  I=/tmp/smoke-installed; rm -rf $I; mkdir -p $I
  cp -r scripts SKILL.md templates templates.en "$I/"
  want="$(awk -F': ' '/^version: / { print $2; exit }' SKILL.md)"
  test "$(bash "$I/scripts/contexto" version)" = "$want"
  F=/tmp/smoke-installed-fix; rm -rf $F
  scaffold_fixture "$F" 2
  printf -- '- [2026-12-05] [net] [✓] heartbeat every 5 s in src/net.ts\n' >> "$F/.claude/context/LEARNINGS.md"
  ( cd /tmp && bash "$I/scripts/check.sh" --check --tier 2 --lang en --dir "$F" )
  ( cd /tmp && bash "$I/scripts/check.sh" --status --tier 2 --lang en --dir "$F" )
  ( cd /tmp && bash "$I/scripts/index.sh" --dir "$F" heartbeat | grep -q 'LEARNINGS.md' )
  # a partial copy without lib/ fails with a clear message, not a cryptic error
  P=/tmp/smoke-partial; rm -rf $P; mkdir -p $P/scripts
  cp scripts/check.sh $P/scripts/
  out="$(bash "$P/scripts/check.sh" --check --tier 1 --dir "$F" 2>&1 || true)"
  printf '%s\n' "$out" | grep -q 'copy the whole scripts/ directory'
}

test_budgets() {
  # budgets.sh documents sourcing from the runner ("From runner: source this
  # file and call test_budgets") and is safe to source: its direct-run block
  # only fires when BASH_SOURCE[0] = $0. The subshell keeps the sourced copy
  # from clobbering this stub's name in the runner's process.
  (
    . "$REPO/tests/budgets.sh"
    test_budgets
  )
}

test_plugin_typecheck() {
  if ! command -v node >/dev/null 2>&1 || ! command -v npm >/dev/null 2>&1; then
    echo "SKIP: no node/npm"
    return 0
  fi
  (
    cd "$REPO/plugins/opencode" || exit 1
    if ! npm install --no-save typescript @types/node >/dev/null 2>&1; then
      echo "SKIP: npm unavailable"
      exit 0
    fi
    npm run typecheck || exit 1
    # runner.test.mjs imports ./runner.ts: strip-types is default only on
    # node >= 22, older node needs the explicit flag.
    if [ "$(node -p 'process.versions.node.split(".")[0]')" -ge 22 ]; then
      npm test || exit 1
    else
      node --experimental-strip-types --test || exit 1
    fi
  )
}

# Production scripts only read: the v2 contract. A recursive/forced delete, rmdir, git rm,
# in-place sed or a mv/cp of a project file must never come back into scripts/.
test_scripts_no_destructive() {
  hits="$(grep -nE '(^|[^[:alnum:]_])(rm[[:space:]]+-[a-zA-Z]*[rR]|rmdir|git[[:space:]]+rm|sed[[:space:]]+-i|mv[[:space:]]|cp[[:space:]])' \
    "$REPO"/scripts/*.sh "$REPO"/scripts/contexto "$REPO"/scripts/lib/*.sh "$REPO"/scripts/win/ctx.mjs 2>/dev/null || true)"
  if [ -n "$hits" ]; then
    printf '%s\n' "$hits" >&2
    echo "production script carries a write/delete verb — scripts must only read" >&2
    return 1
  fi
}

# --- runner -----------------------------------------------------------------
ALL="syntax launcher shellcheck exec_bit sync_checks budgets check_readonly check_missing installed_copy scripts_no_destructive index_sh index_filters memory hooks hook_sh plugin_typecheck"

if [ "${1:-}" = "--list" ]; then
  echo "$ALL" | tr ' ' '\n'
  exit 0
fi

fail=0
for name in ${@:-$ALL}; do
  fn="test_$name"
  if ! declare -F "$fn" >/dev/null; then
    echo "FAIL: $name (no such test)" >&2
    fail=1
    continue
  fi
  if ( set -e; set -o pipefail; "$fn" ); then
    echo "PASS: $name"
  else
    echo "FAIL: $name" >&2
    fail=1
    break   # stop on the first failure, like the CI steps did
  fi
done
exit $fail
