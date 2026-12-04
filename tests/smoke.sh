#!/usr/bin/env bash
# smoke.sh — extractable smoke tests for the contexto skill.
# Runs everything when called with no args; accepts function names to run a
# subset (`./tests/smoke.sh launcher memory`) and --list to list them.
# Exit 1 on the first failing group; each group prints "PASS: <name>".
set -u

REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$REPO"

# Portable sed -i (GNU needs no arg, BSD needs an empty arg) and portable
# backdating of a file's mtime (GNU touch -d vs BSD touch -t).
sed_inplace() {
  local expr="$1"; shift
  if sed --version >/dev/null 2>&1; then sed -i "$expr" "$@"; else sed -i '' "$expr" "$@"; fi
}
backdate_60d() {
  if touch -d '60 days ago' "$1" 2>/dev/null; then
    :
  else
    touch -t "$(date -v-60d +%Y%m%d0000)" "$1"
  fi
}
has_node() { command -v node >/dev/null 2>&1; }

test_syntax() {
  bash -n scripts/init.sh && bash -n scripts/install.sh && bash -n scripts/index.sh && bash -n scripts/hook.sh && bash -n .githooks/pre-commit
}

test_launcher() {
  if ! has_node; then echo "SKIP: no node"; return 0; fi
  L=/tmp/smoke-launcher; rm -rf $L
  ./scripts/init.sh --tier 2 --lang en --yes --dir $L >/dev/null
  printf -- '- [2026-08-20] [net] [✓] heartbeat every 5 s\n' >> $L/.claude/context/LEARNINGS.md
  # on POSIX the launcher execs the script itself: same stdout, same exit code
  node scripts/win/ctx.mjs index.sh --dir $L heartbeat | grep -c 'LEARNINGS.md:.*heartbeat'
  node scripts/win/ctx.mjs init.sh --check --dir $L
  # a script's own failure becomes the launcher's exit code
  test "$(node scripts/win/ctx.mjs index.sh --dir /tmp/nope >/dev/null 2>&1; echo $?)" = 1
  test "$(node scripts/win/ctx.mjs missing.sh >/dev/null 2>&1; echo $?)" = 1
  test "$(node scripts/win/ctx.mjs >/dev/null 2>&1; echo $?)" = 1
  # Windows paths are translated only on Windows; on POSIX they are passed through
  node -e 'const {execFileSync}=require("child_process"); const out=execFileSync(process.execPath,["scripts/win/ctx.mjs","--help"],{encoding:"utf8"}); if(!out.includes("WSL")) process.exit(1)'
}

test_shellcheck() {
  if ! command -v shellcheck >/dev/null 2>&1; then echo "SKIP: no shellcheck"; return 0; fi
  shellcheck -S warning scripts/init.sh scripts/install.sh scripts/index.sh scripts/hook.sh .githooks/pre-commit
}

test_exec_bit() {
  test -x scripts/init.sh && test -x scripts/install.sh && test -x scripts/index.sh && test -x scripts/hook.sh && test -x .githooks/pre-commit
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
  # --check is read-only: stamp_checked appears exactly twice (definition + normal-path call)
  test "$(grep -c 'stamp_checked' scripts/init.sh)" = 2
}

# Shared scaffold for the tiers-dependent groups (idempotency, --index tail
# check, index.sh, hooks). Runs the tier smoke once; later calls are no-ops.
_ensure_smoke_en() {
  [ -f /tmp/smoke-en/CLAUDE.md ] && return 0
  test_smoke_tiers
}

test_smoke_tiers() {
  rm -rf /tmp/smoke-pt /tmp/smoke-en /tmp/smoke-t3 /tmp/smoke-mono /tmp/smoke-proj /tmp/smoke-old /tmp/smoke-bmad /tmp/smoke-hist
  mkdir -p /tmp/smoke-pt /tmp/smoke-en /tmp/smoke-t3 /tmp/smoke-mono/packages/foo /tmp/smoke-proj /tmp/smoke-hist
  ./scripts/init.sh --tier 1 --lang pt --yes --dir /tmp/smoke-pt
  ./scripts/init.sh --tier 2 --lang en --yes --todo --dir /tmp/smoke-en
  ./scripts/init.sh --tier 3 --lang en --yes --dir /tmp/smoke-t3
  test -f /tmp/smoke-pt/.claude/context/MAP.md
  test -f /tmp/smoke-en/.claude/context/STATUS.md
  test -f /tmp/smoke-en/.claude/context/TODO.md
  ! grep -q "TODO.md" /tmp/smoke-en/CLAUDE.md            # inactive TODO is not imported
  test ! -f /tmp/smoke-t3/.claude/context/TODO.md       # no TODO without --todo
  grep -q "Project map" /tmp/smoke-en/.claude/context/MAP.md
  # tier 3: BUGS.md ships, WORKFLOW.md never blank
  test -f /tmp/smoke-t3/.claude/context/BUGS.md
  test ! -f /tmp/smoke-t3/.claude/context/WORKFLOW.md
  # tier 1 auto-block labels follow template language
  grep -q "gerado em" /tmp/smoke-pt/.claude/context/MAP.md
  # monorepo auto-detects tier 3
  ./scripts/init.sh --tier auto --yes --dir /tmp/smoke-mono | grep -c "tier=3"
  # tool dirs don't count: 250 files under _bmad/ must not push the tier (with
  # them counted this would be tier 3). With no TTY the 1-2 tie goes to 2, the
  # multi-session default; an explicit one-shot request still gives 1.
  mkdir -p /tmp/smoke-bmad/_bmad/.git && for i in $(seq 1 250); do : > /tmp/smoke-bmad/_bmad/f$i; : > /tmp/smoke-bmad/_bmad/.git/f$i; done
  ./scripts/init.sh --tier auto --yes --dir /tmp/smoke-bmad | grep -c "tier=2"
  CONTEXTO_ASSUME_MULTISESSAO=0 ./scripts/init.sh --tier auto --dir /tmp/smoke-bmad | grep -c "tier=1"
  git -C /tmp/smoke-hist init -q
  for d in 2026-09-27 2026-09-30; do GIT_AUTHOR_DATE=${d}T12:00 GIT_COMMITTER_DATE=${d}T12:00 git -C /tmp/smoke-hist -c user.name=ci -c user.email=ci@ci commit -q --allow-empty -m $d; done
  ./scripts/init.sh --tier auto --yes --dir /tmp/smoke-hist | grep -c "tier=2"
  # old format: warn, then --migrate keeps the text and adds frontmatter + auto block
  mkdir -p /tmp/smoke-old/.claude/context && printf '# Status\n\nOLD_MANUAL\n' > /tmp/smoke-old/.claude/context/STATUS.md
  ./scripts/init.sh --tier 2 --yes --dir /tmp/smoke-old 2>&1 | grep -c "old format: STATUS.md"
  ./scripts/init.sh --tier 2 --yes --migrate --dir /tmp/smoke-old
  head -1 /tmp/smoke-old/.claude/context/STATUS.md | grep -cx -- "---"
  grep -q "OLD_MANUAL" /tmp/smoke-old/.claude/context/STATUS.md
  test -f /tmp/smoke-old/.claude/context/STATUS.md.bak
  test "$(grep -c '<!-- auto:start -->' /tmp/smoke-old/.claude/context/STATUS.md)" = 1
}

test_idempotency() {
  _ensure_smoke_en
  echo "MANUAL_LINE_DO_NOT_DELETE" >> /tmp/smoke-en/.claude/context/STATUS.md
  sed_inplace 's/^active: false/active: true/' /tmp/smoke-en/.claude/context/TODO.md
  ./scripts/init.sh --tier 2 --lang en --yes --dir /tmp/smoke-en
  grep -q "MANUAL_LINE_DO_NOT_DELETE" /tmp/smoke-en/.claude/context/STATUS.md
  grep -q "^active: true" /tmp/smoke-en/.claude/context/TODO.md
  grep -q "@.claude/context/TODO.md" /tmp/smoke-en/CLAUDE.md   # imported once active
  grep -q "^updated: $(date +%F)" /tmp/smoke-en/.claude/context/STATUS.md
  grep -q "^tier: 2" /tmp/smoke-en/.claude/context/STATUS.md
}

test_inbox() {
  if ! has_node; then echo "SKIP: no node"; return 0; fi
  D=/tmp/smoke-inbox; rm -rf $D
  ./scripts/init.sh --tier 2 --lang en --yes --dir $D >/dev/null
  test -d $D/.claude/context/inbox              # scaffolded at tier 2+
  L=$D/.claude/context/LEARNINGS.md
  printf -- '- [2026-08-20] [net] [✓] heartbeat every 5 s\n' >> $L
  printf -- '- [2026-08-20] [algo] → memory/algo.md — 1 entry: sort order\n' >> $L
  mkdir -p $D/.claude/context/memory
  printf -- '# Algo\n\n- [2026-08-01] [algo] [✓] merge sort — stable\n' > $D/.claude/context/memory/algo.md
  printf -- '- [2026-08-20] [net] [✓] heartbeat every 5 s\n- [2026-12-04] [algo] [✓] skip-list lookup is O(log n) — check before a linear scan\nthis line is not in the entry format\n' > $D/.claude/context/inbox/20261204-101010-ci.md
  # index.sh lists the unmerged candidates with an inbox/ prefix
  node scripts/win/ctx.mjs index.sh --dir $D skip-list | grep -q 'inbox/20261204-101010-ci'
  ./scripts/init.sh --merge --tier 2 --dir $D
  grep -q 'skip-list lookup' $D/.claude/context/memory/algo.md   # tag with pointer → memory/
  test "$(grep -c 'heartbeat every 5 s' $L)" = 1                 # dup not duplicated
  grep -q '! invalid: this line is not in the entry format' $D/.claude/context/inbox/merged/20261204-101010-ci.md
  test ! -e $D/.claude/context/inbox/20261204-101010-ci.md       # processed file moved
  ./scripts/init.sh --merge --tier 2 --dir $D | grep -q 'nothing to merge'   # idempotent
  ! ./scripts/init.sh --merge --tier 2 --dir $D --check >/dev/null 2>&1      # merge runs alone
}

test_guards() {
  _ensure_smoke_en
  # An unbalanced auto block used to swallow the rest of the file, silently.
  D=/tmp/smoke-guard; rm -rf $D; mkdir -p $D/.claude/context
  printf -- '---\nupdated: 2020-01-01\ntier: 1\n---\n\n# Mapa\n\n<!-- auto:start -->\nvelho\n\n## A mao (NAO_PODE_SUMIR)\n' > $D/.claude/context/MAP.md
  ./scripts/init.sh --tier 1 --yes --dir $D 2>&1 | grep -c "unbalanced"
  grep -q 'NAO_PODE_SUMIR' $D/.claude/context/MAP.md
  # CLI validation
  ! ./scripts/init.sh --tier 7 --dir $D 2>/dev/null
  ! ./scripts/init.sh --lang xx --dir $D 2>/dev/null
  ! ./scripts/init.sh --tier 2>/dev/null
  # Portability: no GNU-only sed -i, and mktemp always gets a template
  ! grep -nE '^[^#]*sed -i' scripts/init.sh
  ! grep -nE 'mktemp\)' scripts/init.sh
  # A consumer that closes the pipe early must not abort the scaffold: with
  # pipefail this used to exit non-zero mid-run and leave half the files.
  P=/tmp/smoke-pipe; rm -rf $P; mkdir -p $P
  ( set -o pipefail; ./scripts/init.sh --tier 2 --yes --dir $P | head -1 >/dev/null )
  test -f $P/.claude/context/LEARNINGS.md
  test -f $P/CLAUDE.md
  # same for the installer's narration, which never touches $HOME with --list
  ( set -o pipefail; ./scripts/install.sh --list | head -1 >/dev/null )
  # --check writes nothing on a virgin project, and reports the missing file
  V=/tmp/smoke-virgin; rm -rf $V; mkdir -p $V; : > $V/a.txt
  ! ./scripts/init.sh --check --tier 1 --dir $V 2>/dev/null
  test ! -e $V/.claude
  # tier 3 stamps BUGS.md like every other context file
  T=/tmp/smoke-stamp; rm -rf $T; mkdir -p $T/apps/x
  ./scripts/init.sh --tier 3 --yes --dir $T >/dev/null
  grep -q "^updated: $(date +%F)" $T/.claude/context/BUGS.md
  # auto-block labels follow the template language
  P=/tmp/smoke-pt2; rm -rf $P; mkdir -p $P
  ./scripts/init.sh --tier 2 --lang pt --yes --dir $P >/dev/null
  grep -q '^data: ' $P/.claude/context/STATUS.md
  grep -q '^date: ' /tmp/smoke-en/.claude/context/STATUS.md
  # an empty packages/ is not a monorepo
  mkdir -p /tmp/smoke-empty-pkg/packages && : > /tmp/smoke-empty-pkg/a.txt
  ./scripts/init.sh --tier auto --yes --dir /tmp/smoke-empty-pkg | grep -c "tier=2"
  # the Run command must not depend on whether jq is installed (dev wins over start)
  J=/tmp/smoke-jq; rm -rf $J; mkdir -p $J
  printf '{"scripts":{"dev":"vite","start":"node .","build":"tsc","test":"vitest"}}\n' > $J/package.json
  ./scripts/init.sh --tier 1 --yes --dir $J >/dev/null
  grep -q 'npm run dev' $J/.claude/context/MAP.md
  # an existing STATUS.md keeps a fresh auto block even when the tier drops to 1
  S=/tmp/smoke-stale; rm -rf $S; mkdir -p $S
  ./scripts/init.sh --tier 2 --lang pt --yes --dir $S >/dev/null   # rótulo "data:" só em pt (CI roda com LANG=C)
  sed_inplace 's/^data: .*/data: 1999-01-01/' $S/.claude/context/STATUS.md
  ./scripts/init.sh --tier 1 --lang pt --yes --dir $S >/dev/null
  grep -q "^data: $(date +%F)" $S/.claude/context/STATUS.md
  # bundle: opt-in, mirrors the import policy, keeps user text, refreshes itself
  B=/tmp/smoke-bundle; rm -rf $B; mkdir -p $B; echo 'REGRA_DO_USUARIO' > $B/AGENTS.md
  ./scripts/init.sh --tier 2 --lang en --yes --bundle --dir $B >/dev/null
  grep -q 'REGRA_DO_USUARIO' $B/AGENTS.md
  test "$(grep -c '^<!-- from ' $B/AGENTS.md)" = 3
  grep -q '@.claude/context/LEARNINGS.md' $B/CLAUDE.md
  ./scripts/init.sh --check --tier 2 --lang en --dir $B
  cp $B/AGENTS.md /tmp/smoke-bundle-1.md
  ./scripts/init.sh --tier 2 --lang en --yes --dir $B >/dev/null   # no-op run
  diff -q /tmp/smoke-bundle-1.md $B/AGENTS.md                      # converged on run 1
  printf '\nBUNDLE_MUST_FOLLOW\n' >> $B/.claude/context/STATUS.md
  ./scripts/init.sh --tier 2 --lang en --yes --dir $B >/dev/null   # refreshes without --bundle
  grep -q 'BUNDLE_MUST_FOLLOW' $B/AGENTS.md
  ./scripts/init.sh --check --tier 2 --lang en --dir $B
  # --check also catches a stale code index, and never writes it
  I=/tmp/smoke-idxstale; rm -rf $I; mkdir -p $I/supabase/migrations
  printf 'create table public.um (id int);\n' > $I/supabase/migrations/001.sql
  ./scripts/init.sh --tier 2 --lang en --yes --index --dir $I >/dev/null
  ./scripts/init.sh --check --tier 2 --lang en --dir $I
  printf 'create table public.dois (id int);\n' > $I/supabase/migrations/002.sql
  ( ./scripts/init.sh --check --tier 2 --lang en --dir $I 2>&1 || true ) | grep -c 'index is stale'
  ! grep -q 'dois' $I/.claude/context/MAP.md          # --check wrote nothing
  ./scripts/init.sh --tier 2 --lang en --yes --dir $I >/dev/null
  ./scripts/init.sh --check --tier 2 --lang en --dir $I
  # --check catches a stale bundle, a placeholder date and an over-budget file
  sed_inplace 's/BUNDLE_MUST_FOLLOW/TAMPERED/' $B/AGENTS.md
  sed_inplace 's/^updated: .*/updated: AAAA-MM-DD/' $B/.claude/context/LEARNINGS.md
  seq 80 >> $B/.claude/context/STATUS.md
  ( ./scripts/init.sh --check --tier 2 --lang en --dir $B 2>&1 || true ) | grep -c 'bundle is stale'
  ( ./scripts/init.sh --check --tier 2 --lang en --dir $B 2>&1 || true ) | grep -c 'placeholder'
  ( ./scripts/init.sh --check --tier 2 --lang en --dir $B 2>&1 || true ) | grep -c 'budget 60'
  ! ./scripts/init.sh --check --tier 2 --lang en --dir $B 2>/dev/null
}

test_improvements() {
  # 1. created: names only on creation; tier change reported once, not per file.
  D=/tmp/smoke-imp; rm -rf $D; mkdir -p $D
  ./scripts/init.sh --tier 2 --lang en --yes --dir $D >/dev/null
  out="$(./scripts/init.sh --tier 2 --lang en --yes --dir $D)"
  test "$(printf '%s\n' "$out" | grep -c '^created: ' || true)" = 0
  out="$(./scripts/init.sh --tier 3 --lang en --yes --dir $D)"
  test "$(printf '%s\n' "$out" | grep -c '^created: BUGS.md$' || true)" = 1
  test "$(printf '%s\n' "$out" | grep -c '^tier: 2 → 3 (3 files)$' || true)" = 1
  out="$(./scripts/init.sh --tier 3 --lang en --yes --dir $D)"
  test "$(printf '%s\n' "$out" | grep -cE '^created: |^tier: ' || true)" = 0
  # 2. backup noise never reaches the MAP top-level listing.
  N=/tmp/smoke-noise; rm -rf $N; mkdir -p $N
  : > $N/x.json.bak-20260101-000000; : > $N/y.orig; : > $N/z~
  ./scripts/init.sh --tier 2 --lang en --yes --dir $N >/dev/null
  test "$(grep -c 'x.json.bak' $N/.claude/context/MAP.md || true)" = 0
  test "$(grep -c 'y.orig' $N/.claude/context/MAP.md || true)" = 0
  test "$(grep -c 'z~' $N/.claude/context/MAP.md || true)" = 0
  # 3. --check sees a prose queue, an inactive TODO with items, and an empty active TODO.
  A=/tmp/smoke-warn; rm -rf $A; mkdir -p $A
  ./scripts/init.sh --tier 2 --lang en --yes --dir $A >/dev/null
  S=$A/.claude/context/STATUS.md
  awk '{print} /^## Pending and blockers$/ {getline; print "- one"; print "- two"; print "- three"}' "$S" > "$S.new"
  mv "$S.new" "$S"
  out="$(./scripts/init.sh --check --tier 2 --lang en --dir $A 2>&1)"
  test "$(printf '%s\n' "$out" | grep -c 'prose queue' || true)" = 1
  test "$(printf '%s\n' "$out" | grep -c 'check: ok' || true)" = 1
  B=/tmp/smoke-todo-off; rm -rf $B; mkdir -p $B
  ./scripts/init.sh --tier 2 --lang en --yes --todo --dir $B >/dev/null
  out="$(./scripts/init.sh --check --tier 2 --lang en --dir $B 2>&1 || true)"
  test "$(printf '%s\n' "$out" | grep -c 'active: false but has open items' || true)" = 1
  ! ./scripts/init.sh --check --tier 2 --lang en --dir $B 2>/dev/null
  C=/tmp/smoke-todo-on; rm -rf $C; mkdir -p $C
  ./scripts/init.sh --tier 2 --lang en --yes --todo --dir $C >/dev/null
  sed_inplace '/^- \[ \]$/d' $C/.claude/context/TODO.md
  sed_inplace 's/^active: false/active: true/' $C/.claude/context/TODO.md
  ./scripts/init.sh --tier 2 --lang en --yes --dir $C >/dev/null
  out="$(./scripts/init.sh --check --tier 2 --lang en --dir $C 2>&1)"
  test "$(printf '%s\n' "$out" | grep -c 'active: true but has no open items' || true)" = 1
  test "$(printf '%s\n' "$out" | grep -c 'check: ok' || true)" = 1
  # 4. paths cited in manual prose: warn-only for a dead link and a stale source.
  P=/tmp/smoke-paths; rm -rf $P; mkdir -p $P/docs
  ./scripts/init.sh --tier 2 --lang en --yes --dir $P >/dev/null
  echo 'see docs/missing.md' >> $P/.claude/context/MAP.md
  echo 'state in .claude/context/STATUS.md' >> $P/.claude/context/MAP.md
  out="$(./scripts/init.sh --check --tier 2 --lang en --dir $P 2>&1)"
  test "$(printf '%s\n' "$out" | grep -c 'which does not exist' || true)" = 1
  test "$(printf '%s\n' "$out" | grep -c 'cites claude/' || true)" = 0
  test "$(printf '%s\n' "$out" | grep -c 'check: ok' || true)" = 1
  : > $P/docs/old.md
  backdate_60d $P/docs/old.md
  echo 'tracker: docs/old.md' >> $P/.claude/context/MAP.md
  out="$(./scripts/init.sh --check --tier 2 --lang en --dir $P 2>&1)"
  test "$(printf '%s\n' "$out" | grep -c 'not modified in 30' || true)" = 1
  # 5. over-budget hint names the oldest dated lines and the tag to promote.
  H=/tmp/smoke-hint; rm -rf $H; mkdir -p $H
  ./scripts/init.sh --tier 2 --lang en --yes --dir $H >/dev/null
  M=$H/.claude/context/MAP.md
  for i in $(seq 1 59); do echo "- filler $i" >> $M; done
  printf -- '- 2020-01-01 oldest alpha\n- 2020-02-02 oldest beta\n- 2021-03-03 oldest gamma\n' >> $M
  out="$(./scripts/init.sh --check --tier 2 --lang en --dir $H 2>&1 || true)"
  test "$(printf '%s\n' "$out" | grep -c 'oldest alpha' || true)" = 1
  test "$(printf '%s\n' "$out" | grep -c 'check: hint: MAP.md' || true)" = 1
  K=/tmp/smoke-hint-l; rm -rf $K; mkdir -p $K
  ./scripts/init.sh --tier 2 --lang en --yes --dir $K >/dev/null
  L=$K/.claude/context/LEARNINGS.md
  for i in $(seq 1 100); do echo "- filler $i" >> $L; done
  printf -- '- [2026-01-01] [net] [x] a\n- [2026-01-02] [net] [x] b\n- [2026-01-03] [net] [x] c\n' >> $L
  out="$(./scripts/init.sh --check --tier 2 --lang en --dir $K 2>&1 || true)"
  test "$(printf '%s\n' "$out" | grep -c "tag 'net' has 3 entries" || true)" = 1
  # 6. --dry-run reports and writes nothing; --check and --dry-run are exclusive.
  R=/tmp/smoke-dry; rm -rf $R; mkdir -p $R
  out="$(./scripts/init.sh --dry-run --tier 2 --lang en --yes --todo --dir $R)"
  test "$(printf '%s\n' "$out" | grep -c 'would create: TODO.md' || true)" = 1
  test ! -e $R/.claude
  test ! -e $R/CLAUDE.md
  ! ./scripts/init.sh --dry-run --check --dir $R 2>/dev/null
  ./scripts/init.sh --tier 2 --lang en --yes --dir $R >/dev/null
  before="$(find "$R" -type f | sort; find "$R" -type f -print0 | sort -z | xargs -0 cksum)"
  ./scripts/init.sh --dry-run --tier 3 --lang en --yes --todo --dir $R >/dev/null
  ./scripts/init.sh --dry-run --tier 2 --lang en --yes --dir $R >/dev/null
  after="$(find "$R" -type f | sort; find "$R" -type f -print0 | sort -z | xargs -0 cksum)"
  test "$before" = "$after"
  test ! -e $R/.claude/context/TODO.md
  out="$(./scripts/init.sh --dry-run --tier 3 --lang en --yes --dir $R)"
  test "$(printf '%s\n' "$out" | grep -c 'would update: MAP.md (tier 2 → 3)' || true)" = 1
}

test_gc() {
  _ensure_smoke_en
  D=/tmp/smoke-gc; rm -rf $D
  ./scripts/init.sh --tier 2 --lang en --yes --dir $D >/dev/null
  L=$D/.claude/context/LEARNINGS.md
  M=$D/.claude/context/memory
  { awk '/^---$/{c++; print; if(c==2) exit; next} c==1{print}' "$L"
    for i in 01 02 03 04 05 06 07 08 09 10; do printf -- '- [2026-01-%s] [big] big fact %s — consequence\n' "$i" "$i"; done
    printf -- '- [2026-03-01] [net] [✓] heartbeat works — keep\n- [2026-03-01] [net] [✓] heartbeat works — keep\n'
    printf -- '- [2020-01-01] [old] [↻ 2020-02-01] replaced thing — superseded\n'
    printf -- '- [2020-01-01] [old] [✗] failed attempt — why it failed\n'
    printf -- '- [2026-12-03] [new] [✓] yesterday fact — still fresh\n'
  } >> "$L"
  before=$(cksum < "$L")
  # --gc --dry-run is the only --dry-run allowed with --gc: lists, writes nothing
  ./scripts/init.sh --gc --dry-run --dir $D | grep -q 'would promote: big (10 entries)'
  ./scripts/init.sh --gc --dry-run --dir $D | grep -q 'would dedup 1 lines'
  test "$before" = "$(cksum < "$L")"
  ! ./scripts/init.sh --gc --check --dir $D >/dev/null 2>&1          # gc runs alone
  ./scripts/init.sh --gc --dir $D | grep -q 'promoted \[big\] → memory/big.md (10 entries)'
  ./scripts/init.sh --gc --dir $D | grep -q 'archived 1 \[↻\] entries'
  test -f "$M/big.md" && test "$(grep -c '\[big\]' "$M/big.md")" = 10
  grep -qF '→ memory/big.md — 10 entries' "$L"
  test "$(grep -c 'heartbeat works' "$L")" = 1                       # dedup, first kept
  grep -q 'replaced thing' "$M/archived.md" && ! grep -q 'replaced thing' "$L"
  grep -q '\[✗\] failed attempt' "$L" && grep -q '\[✓\] yesterday fact' "$L"  # ✓/✗ never aged out
  test -f "$L.bak-gc"
  ./scripts/init.sh --gc --dir $D | grep -q 'nothing to do'          # idempotent
  ./scripts/init.sh --check --tier 2 --lang en --dir $D              # --check still passes
  CONTEXTO_SKILL_DIR="$PWD" ./scripts/contexto gc --dir $D | grep -q 'nothing to do'
}

test_opencode_carrier() {
  # opencode V2 ignores CLAUDE.md: the carrier is `instructions` or the AGENTS bundle.
  D=/tmp/smoke-oc; rm -rf $D; mkdir -p $D/.opencode
  ./scripts/init.sh --tier 2 --lang en --yes --dir $D >/dev/null
  ! ./scripts/init.sh --check --tier 2 --lang en --dir $D 2>/dev/null
  ( ./scripts/init.sh --check --tier 2 --lang en --dir $D 2>&1 || true ) | grep -c 'opencode will not see'
  ./scripts/init.sh --tier 2 --lang en --yes --opencode --dir $D >/dev/null
  python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); assert ".claude/context/LEARNINGS.md" in d["instructions"]' $D/opencode.json
  ./scripts/init.sh --check --tier 2 --lang en --dir $D
  cp $D/opencode.json /tmp/smoke-oc-1.json
  ./scripts/init.sh --tier 2 --lang en --yes --dir $D >/dev/null
  diff -q /tmp/smoke-oc-1.json $D/opencode.json                    # idempotent
  test "$(find $D -maxdepth 1 -name 'opencode.json.bak-*' | wc -l)" = 0  # creation: nothing to back up
  # JSONC: comments and unrelated keys survive, missing entries are appended
  J=/tmp/smoke-oc-jsonc; rm -rf $J; mkdir -p $J
  printf '{\n  // keep me\n  "model": "x/y",\n  "instructions": ["docs/style.md"],\n}\n' > $J/opencode.jsonc
  ./scripts/init.sh --tier 2 --lang en --yes --opencode --dir $J >/dev/null
  grep -q '// keep me' $J/opencode.jsonc
  grep -q '"model": "x/y"' $J/opencode.jsonc
  grep -q '"docs/style.md"' $J/opencode.jsonc
  grep -q '".claude/context/MAP.md"' $J/opencode.jsonc
  test "$(find $J -maxdepth 1 -name 'opencode.jsonc.bak-*' | wc -l)" = 1  # edit keeps one timestamped backup
  # an incomplete list is a check failure
  sed_inplace '\|\.claude/context/LEARNINGS.md|d' $D/opencode.json
  ( ./scripts/init.sh --check --tier 2 --lang en --dir $D 2>&1 || true ) | grep -c 'instructions is missing'
  # invalid JSONC is left untouched
  K=/tmp/smoke-oc-bad; rm -rf $K; mkdir -p $K
  printf '{ "instructions": [ "x" \n' > $K/opencode.json
  cp $K/opencode.json /tmp/smoke-oc-bad-before
  ./scripts/init.sh --tier 2 --lang en --yes --opencode --dir $K >/dev/null 2>&1
  diff -q /tmp/smoke-oc-bad-before $K/opencode.json
}

test_index_flag() {
  _ensure_smoke_en
  D=/tmp/smoke-idx; rm -rf $D
  mkdir -p $D/supabase/migrations $D/supabase/functions/pagar $D/supabase/functions/_shared $D/src $D/api
  printf 'create table public.pedidos (id int);\nalter table pedidos enable row level security;\ncreate policy "dono le"\n  on public.pedidos for select using (true);\ncreate table bairros (id int);\n' > $D/supabase/migrations/0001_init.sql
  printf 'create or replace function public.criar_pedido(p jsonb) returns int as $$ select 1 $$ language sql;\n' > $D/supabase/migrations/0002_rpc.sql
  : > $D/supabase/functions/pagar/index.ts; : > $D/supabase/functions/_shared/index.ts
  printf '<Route path="/r/:slug" element={<Loja />} />\n<Route path="*" element={<NotFound />} />\n' > $D/src/App.tsx
  printf "app.post('/webhook', h)\n" > $D/api/server.ts
  ./scripts/init.sh --tier 2 --lang en --yes --index --dir $D
  M=$D/.claude/context/MAP.md
  grep -q '<!-- auto:start index -->' $M
  grep -q 'pedidos  rls 1p  0001_init.sql:1' $M          # policy "on" on the next line counts
  grep -q 'bairros  NO-RLS 0p' $M
  grep -q 'criar_pedido  0002_rpc.sql:1' $M
  grep -q 'pagar  supabase/functions/pagar/index.ts:1' $M
  ! grep -q '_shared' $M                                  # helper dirs are not functions
  grep -q '/r/:slug  src/App.tsx:1' $M
  ! grep -q -- '- \*  ' $M                                # wildcard route skipped
  grep -q 'POST /webhook  api/server.ts:1' $M
  # RLS on a continuation line and FORCE are still RLS; a policy whose name
  # contains " on " counts for its own table; flat netlify functions appear.
  printf 'create table public.gama (id int);\nalter table public.gama\n  enable row level security;\ncreate policy "le on own" on public.gama for select using (true);\n' > $D/supabase/migrations/0004_rls.sql
  mkdir -p $D/netlify/functions && : > $D/netlify/functions/plano.ts
  ./scripts/init.sh --tier 2 --lang en --yes --dir $D
  grep -q 'gama  rls 1p  0004_rls.sql:1' $M
  grep -q 'plano  netlify/functions/plano.ts:1' $M
  # refreshed without the flag once present; budget awk skips both auto blocks
  printf 'create table extra (id int);\n' > $D/supabase/migrations/0003_extra.sql
  ./scripts/init.sh --tier 2 --lang en --yes --dir $D
  grep -q 'extra  NO-RLS' $M
  test "$(grep -c '<!-- auto:start index -->' $M)" = 1
  ! awk '/<!-- auto:start/{s=1} !s{print} /<!-- auto:end/{s=0}' $M | grep -c 'pedidos'
  # no --index, no block
  ! grep -q 'auto:start index' /tmp/smoke-pt/.claude/context/MAP.md
  # git repo: uncommitted files count; JSX path= on its own line; a single code file keeps its name
  J=/tmp/smoke-jsx; rm -rf $J; mkdir -p $J/src && git -C $J init -q
  printf '<Route\n  path="/painel"\n/>\n' > $J/src/App.tsx
  ./scripts/init.sh --tier 1 --yes --index --dir $J
  grep -q '/painel  src/App.tsx:2' $J/.claude/context/MAP.md
}

test_index_sh() {
  _ensure_smoke_en
  L=/tmp/smoke-en/.claude/context/LEARNINGS.md
  printf -- '- [2026-08-20] [net] [✗] free the name on close — never fires on minimize\n' >> "$L"
  printf -- '- [2026-08-23] [net] [✓] app heartbeat every 5 s\n  frees the name — tested on tablet\n' >> "$L"
  ./scripts/index.sh --dir /tmp/smoke-en | grep -c "LEARNINGS.md — 2 entries"
  ./scripts/index.sh --dir /tmp/smoke-en | grep -c "(✓1 ✗1)"
  ./scripts/index.sh --dir /tmp/smoke-en -x | grep -c "on close"
  ! ./scripts/index.sh --dir /tmp/smoke-en -x | grep -c "heartbeat"
  ./scripts/index.sh --dir /tmp/smoke-en tablet | grep -c "LEARNINGS.md:.*heartbeat"
  printf -- '- [2026-08-25] [ui] the [✗] icon is red\n' >> "$L"     # ✗ in the text is no verdict
  test "$(./scripts/index.sh --dir /tmp/smoke-en -x | grep -c 2026-08)" = 1
}

test_index_filters() {
  _ensure_smoke_en
  L=/tmp/smoke-en/.claude/context/LEARNINGS.md
  printf -- '- [2020-01-05] [decisão] old note about src/net.ts — consequence A\n' >> "$L"
  # --tag: accent + case fold, exact match (not substring)
  ./scripts/index.sh --dir /tmp/smoke-en --tag decisao | grep -c 2020-01-05
  ./scripts/index.sh --dir /tmp/smoke-en --tag NET -n 0 | grep -c 'net'
  ! ./scripts/index.sh --dir /tmp/smoke-en --tag net -n 0 | grep -c 2020-01-05
  # --since: lexical ISO compare, entries without date are excluded
  ./scripts/index.sh --dir /tmp/smoke-en --since 2026-01-01 | grep -c 2026-08-2
  ! ./scripts/index.sh --dir /tmp/smoke-en --since 2026-01-01 | grep -c 2020-01-05
  # --file: cited path in the entry text
  ./scripts/index.sh --dir /tmp/smoke-en --file 'src/net' | grep -c 2020-01-05
  # combined: filter -> -x -> cap
  ./scripts/index.sh --dir /tmp/smoke-en --tag net --since 2026-01-01 -x | grep -c 'on close'
  ! ./scripts/index.sh --dir /tmp/smoke-en --tag net --since 2026-01-01 -x | grep -c heartbeat
  ./scripts/index.sh --dir /tmp/smoke-en --since 2026-08-01 -n 1 | wc -l | grep -qx 1
  # --stats: text report + single JSON object (all keys present, python-validated)
  ./scripts/index.sh --dir /tmp/smoke-en --stats | grep -c 'stats: files='
  ./scripts/index.sh --dir /tmp/smoke-en --stats | grep -c 'stats: budget: LEARNINGS.md'
  ./scripts/index.sh --dir /tmp/smoke-en --stats | grep -c 'MAP.md n/a (not scanned)'
  ./scripts/index.sh --dir /tmp/smoke-en --stats --json | tail -1 \
    | python3 -c 'import json,sys; d=json.load(sys.stdin); assert all(k in d for k in ("files","entries","verdicts","tags","oldest","budget"))'
  # flag validation: missing arg / bad date -> usage + exit 1
  ( ./scripts/index.sh --dir /tmp/smoke-en --tag 2>/dev/null; test $? = 1 )
  ( ./scripts/index.sh --dir /tmp/smoke-en --file 2>/dev/null; test $? = 1 )
  ( ./scripts/index.sh --dir /tmp/smoke-en --since 2026-1-01 2>/dev/null; test $? = 1 )
}

test_memory() {
  M=/tmp/smoke-mem; rm -rf $M
  ./scripts/init.sh --tier 2 --lang en --yes --dir $M >/dev/null
  C=$M/.claude/context
  mkdir -p $C/memory
  printf -- '---\nupdated: 2026-09-01\n---\n\n# net\n\n- [2026-09-01] [net] [✗] free the name on close — never fires on minimize\n- [2026-09-02] [net] [✓] heartbeat every 5 s in src/net.ts frees it\n' > $C/memory/net.md
  printf -- '- [2026-09-03] [net] → memory/net.md — 2 entries: socket lifecycle\n' >> $C/LEARNINGS.md
  # recall reaches the cold tier; -x still filters by verdict
  ./scripts/index.sh --dir $M | grep -c 'net.md — 2 entries'
  ./scripts/index.sh --dir $M -x | grep -c 'on close'
  ./scripts/index.sh --dir $M heartbeat | grep -c 'memory/net.md'
  ./scripts/init.sh --check --tier 2 --lang en --dir $M
  # a pointer whose file vanished is caught
  mv $C/memory/net.md $C/memory/net2.md
  ( ./scripts/init.sh --check --tier 2 --lang en --dir $M 2>&1 || true ) | grep -c 'does not exist'
  mv $C/memory/net2.md $C/memory/net.md
  # the cold folder is never imported
  echo '@.claude/context/memory/net.md' >> $M/CLAUDE.md
  ( ./scripts/init.sh --check --tier 2 --lang en --dir $M 2>&1 || true ) | grep -c 'never imported'
  sed_inplace '\|@.claude/context/memory/net.md|d' $M/CLAUDE.md
  # the pointer list has its own budget
  for i in $(seq 1 16); do printf -- "- [2026-09-04] [t$i] → memory/net.md — x\n" >> $C/LEARNINGS.md; done
  ( ./scripts/init.sh --check --tier 2 --lang en --dir $M 2>&1 || true ) | grep -c 'pointers, budget 15'
  # a memory file still on the placeholder date is caught
  printf -- '---\nupdated: YYYY-MM-DD\n---\n\n- [2026-09-05] [x] fato\n' > $C/memory/old.md
  ( ./scripts/init.sh --check --tier 2 --lang en --dir $M 2>&1 || true ) | grep -c 'memory/old.md: updated: is still the template placeholder'
}

test_hooks() {
  # Reuses the scaffold from the memory group above.
  [ -f /tmp/smoke-mem/CLAUDE.md ] || test_memory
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
  _ensure_smoke_en
  D=/tmp/smoke-en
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

test_install_matrix() {
  mkdir -p /tmp/smoke-proj   # own isolation: the group must not depend on smoke_tiers
  ./scripts/install.sh --list
  ./scripts/install.sh --only claude --copy --force --uninstall || true
  cd /tmp/smoke-proj && "$REPO/scripts/install.sh" --only claude,opencode,agents --project
  test -d /tmp/smoke-proj/.claude/skills/contexto
  test -d /tmp/smoke-proj/.agents/skills/contexto
  test -d /tmp/smoke-proj/.opencode/skills/contexto
  test -f /tmp/smoke-proj/.opencode/commands/context.md
  test -f /tmp/smoke-proj/.opencode/commands/contexto.md
  test -f /tmp/smoke-proj/.opencode/plugins/contexto/index.ts
  # --uninstall --project undoes the project copies and never touches $HOME
  cd /tmp/smoke-proj && "$REPO/scripts/install.sh" --only claude,opencode,agents --project --uninstall
  test ! -e /tmp/smoke-proj/.claude/skills/contexto
  test ! -e /tmp/smoke-proj/.agents/skills/contexto
  test ! -e /tmp/smoke-proj/.opencode/skills/contexto
  test ! -e /tmp/smoke-proj/.opencode/commands/context.md
  test ! -e /tmp/smoke-proj/.opencode/commands/contexto.md
  test ! -e /tmp/smoke-proj/.opencode/plugins/contexto
  # --only agents --project installs that target alone
  cd /tmp/smoke-proj && "$REPO/scripts/install.sh" --only agents --project
  test -d /tmp/smoke-proj/.agents/skills/contexto
  test ! -e /tmp/smoke-proj/.claude/skills/contexto
}

# The --copy install must be self-contained: init.sh sources scripts/lib/*.sh
# relative to its own location, so a partial copy (no lib/) would break at
# runtime with nothing testing it. This group installs into a throwaway HOME,
# runs init and --check from the COPY, and exercises the contexto launcher's
# SKILL_DIR resolution from the copy too.
test_installed_copy() {
  H=/tmp/inst-home
  P=/tmp/inst-proj
  rm -rf $H $P
  mkdir -p $H
  # HOME is passed on the command line so every install.sh subprocess sees it;
  # agents is the zero-cost target and this is a global (non-project) copy.
  HOME=$H ./scripts/install.sh --only agents --copy --force
  C=$H/.agents/skills/contexto
  test -d $C/scripts/lib                       # the copy carries scripts/lib
  test -f $C/SKILL.md
  bash $C/scripts/init.sh --tier 2 --lang en --yes --dir $P >/dev/null
  test -f $P/.claude/context/MAP.md
  test -f $P/.claude/context/STATUS.md
  test -f $P/.claude/context/LEARNINGS.md
  # a fresh scaffold stamps `updated:` with today, so --check passes as-is
  bash $C/scripts/init.sh --check --tier 2 --lang en --dir $P   # exit 0
  # the launcher resolves SKILL_DIR from the copy: version comes from the
  # copied SKILL.md, and index runs against the scaffold without path errors
  v="$(HOME=$H bash $C/scripts/contexto version)"
  test -n "$v"
  test "$v" != "unknown"
  grep -q "^version: $v$" $C/SKILL.md      # version is the copy's, not the repo's
  HOME=$H bash $C/scripts/contexto index --dir $P heartbeat 2>/dev/null
  rm -rf $H $P
}

test_cli_promote() {
  if ! has_node; then echo "SKIP: no node"; return 0; fi
  CTX=./scripts/contexto
  # version comes from SKILL.md's frontmatter
  v="$("$CTX" version)"
  test -n "$v" && test "$v" != "unknown"
  # usage on no args / --help
  "$CTX" usage >/dev/null 2>&1 || true   # unknown subcommand path exits 1 + usage
  test "$("$CTX" --help | head -1)" = "Usage: contexto <subcommand> [args...]"
  # init passthrough reaches init.sh (exits 0 on a fresh dir with --check? no: use --help of subcommand via init.sh semantics)
  # promote: requires the context directory to exist
  D=/tmp/smoke-cli; rm -rf $D; mkdir -p $D
  ( cd $D && ! "$OLDPWD/$CTX" promote --tag t --fact f --verdict ✓ 2>/dev/null )   # no .claude/context yet
  ( cd $D && "$OLDPWD/$CTX" init --tier 2 --lang en --yes >/dev/null )
  L=$D/.claude/context/LEARNINGS.md
  # default target: appends a dated, tagged, verdict line to LEARNINGS.md
  ( cd $D && "$OLDPWD/$CTX" promote --tag net --fact "heartbeat every 5 s" --verdict ✓ >/dev/null )
  grep -q -- "- [$(date +%F)] [net] [✓] heartbeat every 5 s" $L
  # memory: appends the file and adds a pointer line
  ( cd $D && "$OLDPWD/$CTX" promote --tag algo --fact "sort order" --verdict ↻ --target memory >/dev/null )
  grep -q -- "- [$(date +%F)] [algo] [✓] sort order" $D/.claude/context/memory/algo.md
  grep -q '→ memory/algo.md' $L
  # bugs fallback: without BUGS.md (tier 2) the line lands in LEARNINGS.md
  ( cd $D && "$OLDPWD/$CTX" promote --tag bug --fact "off by one" --verdict ✗ --target bugs >/dev/null )
  grep -q -- "- [$(date +%F)] [bug] [✗] off by one" $L
  # verdict validation and missing args
  ( cd $D && ! "$OLDPWD/$CTX" promote --tag t --fact f --verdict MAYBE 2>/dev/null )
  ( cd $D && ! "$OLDPWD/$CTX" promote --tag t --fact f 2>/dev/null )
  # unknown subcommand exits 1
  ! "$CTX" nonsense 2>/dev/null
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

# --- runner -----------------------------------------------------------------
ALL="syntax launcher shellcheck exec_bit sync_checks budgets smoke_tiers idempotency inbox guards improvements gc opencode_carrier index_flag index_sh index_filters memory hooks hook_sh install_matrix installed_copy cli_promote plugin_typecheck"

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
