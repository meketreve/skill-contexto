#!/usr/bin/env bash
# budgets.sh — sync test for the budget limits (P1.3).
# The ceilings (60/60/100/15) live in several places that must never drift apart:
#   1. scripts/init.sh              — --check and --status counting, merge hint, pointer budget
#   2. plugins/opencode/index.ts    — BUDGET constant
#   3. SKILL.md §4 and reference/budgets.md — the numbers in prose
# This test extracts each and compares. Any divergence (or any source whose
# format changed so the extraction finds nothing) FAILS loudly with exit 1 —
# no SKIP: the whole point is that nobody changes one side without the other.
#
# Standalone:  bash tests/budgets.sh
# From runner: source this file and call test_budgets (see tests/smoke.sh).
set -u

REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)

FAILS=0
fail() { echo "FAIL: $*"; FAILS=$((FAILS + 1)); }

# Extract the MAP/STATUS/TODO budget. The `case` lived in check_mode/status_mode;
# since the P1.2 split those live in scripts/lib/check.sh — check both files.
init_files() {
  printf '%s\n' "$REPO/scripts/init.sh"
  [ -f "$REPO/scripts/lib/check.sh" ] && printf '%s\n' "$REPO/scripts/lib/check.sh"
}

init_map_status() {
  local all
  all="$(grep -E 'STATUS\.md[|]TODO\.md[|]MAP\.md\) max=[0-9]+' $(init_files) 2>/dev/null \
    | sed -E 's/.*max=([0-9]+).*/\1/' || true)"
  [ -n "$all" ] || { echo "FORMAT-CHANGED"; return; }
  [ "$(printf '%s\n' "$all" | sort -u | wc -l)" -eq 1 ] || { echo "DIVERGED($all)"; return; }
  printf '%s' "$(printf '%s\n' "$all" | head -n 1)"
}

init_learnings() {
  local all
  all="$(grep -E 'LEARNINGS\.md\) max=[0-9]+' $(init_files) 2>/dev/null \
    | sed -E 's/.*max=([0-9]+).*/\1/' || true)"
  [ -n "$all" ] || { echo "FORMAT-CHANGED"; return; }
  [ "$(printf '%s\n' "$all" | sort -u | wc -l)" -eq 1 ] || { echo "DIVERGED($all)"; return; }
  printf '%s' "$(printf '%s\n' "$all" | head -n 1)"
}

init_pointers() {
  local v
  v="$(grep -E -e '-le [0-9]+ \] [|]{2} check_fail "LEARNINGS\.md: .* memory pointers, budget' $(init_files) 2>/dev/null \
    | sed -E 's/.*-le ([0-9]+).*/\1/' || true)"
  [ -n "$v" ] || { echo "FORMAT-CHANGED"; return; }
  printf '%s' "$v"
}

init_merge_hint() {
  local v
  v="$(grep -F 'over budget (' "$REPO/scripts/init.sh" \
    | grep -oE '/[0-9]+[^0-9]' | grep -oE '[0-9]+' | head -n 1 || true)"
  [ -n "$v" ] || { echo "FORMAT-CHANGED"; return; }
  printf '%s' "$v"
}

# The plugin's BUDGET constant: parse the block following `const BUDGET`.
plugin_budget() { # name e.g. LEARNINGS.md
  local v
  v="$(sed -n '/const BUDGET: Record<string, number> = {/,/}/p' "$REPO/plugins/opencode/index.ts" 2>/dev/null \
    | grep -E "\"$1\"[[:space:]]*:[[:space:]]*[0-9]+" \
    | sed -E 's/.*:[[:space:]]*([0-9]+).*/\1/' || true)"
  [ -n "$v" ] || { echo "FORMAT-CHANGED"; return; }
  printf '%s' "$v"
}

doc_budgets_md() { # file column-name; prints the number from the table row
  local f="$1" name="$2" v
  v="$(grep -E "^\|[\t ]+\`?$name\`?[\t ]*\|[\t ]*[0-9]+ lines" "$f" \
    | sed -E 's/.*\|[\t ]*([0-9]+).*/\1/' || true)"
  [ -n "$v" ] || { echo "FORMAT-CHANGED"; return; }
  printf '%s' "$v"
}

# SKILL.md §4 prose: "manual-part budget (60/60/60/100 outside auto
# blocks, and 15 for the LEARNINGS.md memory pointer list)".
skill_quartet() {
  local v
  v="$(grep -oE '[0-9]+/[0-9]+/[0-9]+/[0-9]+ outside auto blocks' "$REPO/SKILL.md" \
    | sed -E 's,/, ,g;s/ outside auto blocks//' || true)"
  [ -n "$v" ] || { echo "FORMAT-CHANGED"; return; }
  printf '%s' "$v"   # "60 60 60 100": status/todo/map/learnings in §5 wording
}

skill_pointers() {
  local v
  v="$(grep -oE 'and 15 for the [`]LEARNINGS[.]md[`]? memory pointer list' "$REPO/SKILL.md" \
    | grep -oE '[0-9]+' | head -n 1 || true)"
  [ -n "$v" ] || { echo "FORMAT-CHANGED"; return; }
  printf '%s' "$v"
}

check_pair() { # label init-value other-source-value other-source-name
  if [ "$2" != "$3" ]; then
    fail "$1: $4 says $3 but init.sh says $2"
  fi
}

require_num() { # label value source
  case "$2" in
    ''|FORMAT-CHANGED*|DIVERGED*) fail "$1: could not read a numeric budget from $3 (format changed?)"; return 1 ;;
  esac
  return 0
}

test_budgets() {
  FAILS=0
  local ims il ip imh
  ims="$(init_map_status)"
  il="$(init_learnings)"
  ip="$(init_pointers)"
  imh="$(init_merge_hint)"

  require_num "init.sh MAP/STATUS/TODO" "$ims" "scripts/init.sh (case ... max=N)"
  require_num "init.sh LEARNINGS" "$il" "scripts/init.sh"
  require_num "init.sh pointer budget" "$ip" "scripts/init.sh (--check)"
  require_num "init.sh merge hint" "$imh" "scripts/init.sh (do_merge hint)"

  # Plugin constant.
  local p_status p_todo p_map p_l
  p_status="$(plugin_budget "STATUS.md")"
  p_todo="$(plugin_budget "TODO.md")"
  p_map="$(plugin_budget "MAP.md")"
  p_l="$(plugin_budget "LEARNINGS.md")"
  require_num "plugin STATUS" "$p_status" "plugins/opencode/index.ts BUDGET" \
    && check_pair "plugin STATUS" "$ims" "$p_status" "plugin BUDGET"
  require_num "plugin TODO" "$p_todo" "plugins/opencode/index.ts BUDGET" \
    && check_pair "plugin TODO" "$ims" "$p_todo" "plugin BUDGET"
  require_num "plugin MAP" "$p_map" "plugins/opencode/index.ts BUDGET" \
    && check_pair "plugin MAP" "$ims" "$p_map" "plugin BUDGET"
  require_num "plugin LEARNINGS" "$p_l" "plugins/opencode/index.ts BUDGET" \
    && check_pair "plugin LEARNINGS" "$il" "$p_l" "plugin BUDGET"

  # Docs.
  local d_status d_todo d_map d_l d_ptr
  d_status="$(doc_budgets_md "$REPO/reference/budgets.md" "STATUS.md")"
  d_todo="$(doc_budgets_md "$REPO/reference/budgets.md" "TODO.md")"
  d_map="$(doc_budgets_md "$REPO/reference/budgets.md" "MAP.md")"
  d_l="$(doc_budgets_md "$REPO/reference/budgets.md" "LEARNINGS.md")"
  d_ptr="$(grep -oE '[0-9]+ lines[\t ]*[\|] Inside' "$REPO/reference/budgets.md" \
    | grep -oE '[0-9]+' | head -n 1 || true)"
  require_num "budgets.md STATUS" "$d_status" "reference/budgets.md" \
    && check_pair "budgets.md STATUS" "$ims" "$d_status" "reference/budgets.md"
  require_num "budgets.md TODO" "$d_todo" "reference/budgets.md" \
    && check_pair "budgets.md TODO" "$ims" "$d_todo" "reference/budgets.md"
  require_num "budgets.md MAP" "$d_map" "reference/budgets.md" \
    && check_pair "budgets.md MAP" "$ims" "$d_map" "reference/budgets.md"
  require_num "budgets.md LEARNINGS" "$d_l" "reference/budgets.md" \
    && check_pair "budgets.md LEARNINGS" "$il" "$d_l" "reference/budgets.md"
  require_num "budgets.md pointers" "$d_ptr" "reference/budgets.md (Memory pointer list)" \
    && check_pair "budgets.md pointers" "$ip" "$d_ptr" "reference/budgets.md"

  # SKILL.md §4 prose.
  local sq sp
  sq="$(skill_quartet)"
  require_num "SKILL.md quartet" "$sq" "SKILL.md §4 ('60/60/60/100 outside auto blocks')"
  if [ "$sq" = "60 60 60 100" ]; then
    check_pair "SKILL.md LEARNINGS" "$il" "100" "SKILL.md §5"
  else
    fail "SKILL.md §5 quartet '$sq' is not the expected 60 60 60 100 shape"
  fi
  sp="$(skill_pointers)"
  require_num "SKILL.md pointers" "$sp" "SKILL.md §4 (memory pointer list)" \
    && check_pair "SKILL.md pointers" "$ip" "$sp" "SKILL.md §4"

  if [ "$FAILS" -eq 0 ]; then
    echo "PASS: budgets in sync (map=$ims status=$ims todo=$ims learnings=$il pointers=$ip)"
    return 0
  fi
  return 1
}

# Allow both direct execution and sourcing by tests/smoke.sh.
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  test_budgets
  exit $?
fi
