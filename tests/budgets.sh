#!/usr/bin/env bash
# budgets.sh — sync test for the budget limits (P1.3).
# The ceilings live in four places that must never drift apart:
#   1. scripts/check.sh           — the `case ...) max=N` in check/status and the pointer -le test
#   2. plugins/opencode/index.ts  — BUDGET constant
#   3. reference/budgets.md       — the limits table
#   4. SKILL.md §4                — the prose ("MAP/STATUS/TODO 60 lines, LEARNINGS 100, memory pointers 15")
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

# scripts/check.sh replaces the lib's check/status modes, so both the budget
# `case` and the pointer test live in this one file.
check_map_status() {
  local all
  all="$(grep -E 'STATUS\.md[|]TODO\.md[|]MAP\.md\) max=[0-9]+' "$REPO/scripts/check.sh" 2>/dev/null \
    | sed -E 's/.*max=([0-9]+).*/\1/' || true)"
  [ -n "$all" ] || { echo "FORMAT-CHANGED"; return; }
  [ "$(printf '%s\n' "$all" | sort -u | wc -l)" -eq 1 ] || { echo "DIVERGED($all)"; return; }
  printf '%s' "$(printf '%s\n' "$all" | head -n 1)"
}

check_learnings() {
  local all
  all="$(grep -E 'LEARNINGS\.md\) max=[0-9]+' "$REPO/scripts/check.sh" 2>/dev/null \
    | sed -E 's/.*max=([0-9]+).*/\1/' || true)"
  [ -n "$all" ] || { echo "FORMAT-CHANGED"; return; }
  [ "$(printf '%s\n' "$all" | sort -u | wc -l)" -eq 1 ] || { echo "DIVERGED($all)"; return; }
  printf '%s' "$(printf '%s\n' "$all" | head -n 1)"
}

check_pointers() {
  local v
  v="$(grep -E -e '-le [0-9]+ \] [|]{2} check_fail "LEARNINGS\.md: .* memory pointers, budget' \
    "$REPO/scripts/check.sh" 2>/dev/null \
    | sed -E 's/.*-le ([0-9]+).*/\1/' || true)"
  [ -n "$v" ] || { echo "FORMAT-CHANGED"; return; }
  printf '%s' "$v"
}

check_pointer_message() {
  local v
  v="$(grep -oE 'memory pointers, budget [0-9]+' "$REPO/scripts/check.sh" 2>/dev/null \
    | grep -oE '[0-9]+' | head -n 1 || true)"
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

doc_budgets_md() { # name; prints the number from the limits table row
  local name="$1" v
  v="$(grep -E '^[|][[:space:]]+[`]?'"$name"'[`]?[[:space:]]*[|][[:space:]]*[0-9]+ lines' "$REPO/reference/budgets.md" \
    | sed -E 's/.*[|][[:space:]]*([0-9]+) lines.*/\1/' || true)"
  [ -n "$v" ] || { echo "FORMAT-CHANGED"; return; }
  printf '%s' "$v"
}

skill_range() {
  local v
  v="$(grep -oE 'MAP/STATUS/TODO [0-9]+ lines' "$REPO/SKILL.md" 2>/dev/null \
    | grep -oE '[0-9]+' | head -n 1 || true)"
  [ -n "$v" ] || { echo "FORMAT-CHANGED"; return; }
  printf '%s' "$v"
}

skill_learnings() {
  local v
  v="$(grep -oE 'LEARNINGS [0-9]+' "$REPO/SKILL.md" 2>/dev/null \
    | grep -oE '[0-9]+' | head -n 1 || true)"
  [ -n "$v" ] || { echo "FORMAT-CHANGED"; return; }
  printf '%s' "$v"
}

skill_pointers() {
  local v
  v="$(grep -oE 'memory pointers [0-9]+' "$REPO/SKILL.md" 2>/dev/null \
    | grep -oE '[0-9]+' | head -n 1 || true)"
  [ -n "$v" ] || { echo "FORMAT-CHANGED"; return; }
  printf '%s' "$v"
}

check_pair() { # label reference-value other-source-value other-source-name
  if [ "$2" != "$3" ]; then
    fail "$1: $4 says $3 but scripts/check.sh says $2"
  fi
}

require_num() { # label value source
  case "$2" in
    ''|FORMAT-CHANGED*|DIVERGED*)
      fail "$1: could not read a numeric budget from $3 (format changed?)"
      return 1 ;;
  esac
  return 0
}

test_budgets() {
  FAILS=0
  local ims il ip ipm
  ims="$(check_map_status)"
  il="$(check_learnings)"
  ip="$(check_pointers)"
  ipm="$(check_pointer_message)"

  require_num "check.sh MAP/STATUS/TODO" "$ims" "scripts/check.sh (case ... max=N)"
  require_num "check.sh LEARNINGS" "$il" "scripts/check.sh (case ... max=N)"
  require_num "check.sh pointer budget" "$ip" "scripts/check.sh (--check)"
  require_num "check.sh pointer message" "$ipm" "scripts/check.sh (--check message)" \
    && check_pair "check.sh pointer message" "$ip" "$ipm" "scripts/check.sh message"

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

  # reference/budgets.md limits table.
  local d_status d_todo d_map d_l d_ptr
  d_status="$(doc_budgets_md "STATUS.md")"
  d_todo="$(doc_budgets_md "TODO.md")"
  d_map="$(doc_budgets_md "MAP.md")"
  d_l="$(doc_budgets_md "LEARNINGS.md")"
  d_ptr="$(doc_budgets_md "Memory pointer list")"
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
  local sr sl sp
  sr="$(skill_range)"
  sl="$(skill_learnings)"
  sp="$(skill_pointers)"
  require_num "SKILL.md MAP/STATUS/TODO" "$sr" "SKILL.md §4" \
    && check_pair "SKILL.md MAP/STATUS/TODO" "$ims" "$sr" "SKILL.md §4"
  require_num "SKILL.md LEARNINGS" "$sl" "SKILL.md §4" \
    && check_pair "SKILL.md LEARNINGS" "$il" "$sl" "SKILL.md §4"
  require_num "SKILL.md pointers" "$sp" "SKILL.md §4" \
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
