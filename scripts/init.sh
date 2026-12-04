#!/usr/bin/env bash
# init.sh — 3-tier context scaffold, zero tokens spent.
# Usage: init.sh [--tier auto|1|2|3] [--dir PROJECT] [--lang auto|pt|en] [--yes] [--todo] [--migrate] [--index] [--bundle] [--opencode] [--check] [--status] [--quiet] [--json] [--dry-run] [--merge] [--gc]
# Only creates missing files; never overwrites manual content.
# <!-- auto:start --> … <!-- auto:end --> blocks belong to the script.
set -euo pipefail
# A consumer that closes the pipe early (`| head`, `| grep -q`) used to kill the scaffold
# with SIGPIPE (exit 141) — sometimes mid-run, leaving half the files on disk. Ignoring the
# signal turns those writes into plain EPIPE errors, which `say` swallows.
trap '' PIPE

TIER="auto"
DIR="."
LANG_OPT="${CONTEXTO_LANG:-auto}"
ASSUME="${CONTEXTO_ASSUME_MULTISESSAO:-}"
WANT_TODO=0
# MIGRATE/WANT_OPENCODE are consumed by lib/check.sh and lib/opencode.sh,
# which init.sh sources below — shellcheck sees them as unused here.
# shellcheck disable=SC2034
MIGRATE=0
WANT_INDEX=0
WANT_BUNDLE=0
WANT_OPENCODE=0
CHECK=0
STATUS=0
QUIET=0
JSON=0
DRY_RUN=0
MERGE=0
GC=0
ASSUME_YES=0

# Narration must never turn a finished scaffold into a failure. A consumer that closes
# the pipe early (`| head`, `| grep -q`) makes the next write fail with EPIPE, and under
# `set -e` that used to abort the run — sometimes mid-scaffold, leaving half the files.
# Every informational line goes through say; file writes are unaffected.
say() { echo "$@" 2>/dev/null || true; }

usage() {
  say "usage: init.sh [--tier auto|1|2|3] [--dir DIR] [--lang auto|pt|en] [--yes] [--todo] [--migrate] [--index] [--bundle] [--opencode] [--check] [--quiet] [--json] [--dry-run]"
  say "  --lang picks the template language (default: auto from \$LANG, pt* → pt, else en)"
  say "  --yes  never prompt (tier 1-2 tie: commits on 2+ days → 2; with no TTY the tie goes to 2,"
  say "         the multi-session default — force one-shot with --tier 1 or CONTEXTO_ASSUME_MULTISESSAO=0)"
  say "  --todo create TODO.md (tier 2+; only for a 3+ step task without an issue tracker)"
  say "  --migrate add frontmatter/auto block to old-format files, keeping the text (backup: .bak)"
  say "  --index  add a code index to MAP.md (tables/RLS, SQL functions, edge functions, routes);"
  say "           once added, every run refreshes it"
  say "  --bundle add AGENTS.md carrying the same files the import policy loads, for harnesses that"
  say "           do not expand @imports (DSH); once added, every run refreshes it"
  say "  --opencode write the same file list into the 'instructions' array of opencode.json"
  say "           (opencode V2 ignores CLAUDE.md); backup on edit, JSONC comments preserved,"
  say "           once added, every run refreshes it"
  say "  --check  read-only: report stale bundle, marker/import/budget problems and broken"
  say "           memory pointers; writes nothing, exits 1 when it finds something"
  say "  --status one-line health: tier, budgets, carriers, missing files (lighter than --check)"
  say "  --quiet  with --check/--status: suppress header, one line on success"
  say "  --json   with --check/--status: one JSON object instead of prose"
  say "  --dry-run print would create/would update/untouched for every file, without writing"
  say "  --merge  consolidate the append-only inbox (.claude/context/inbox/*.md) into"
  say "           LEARNINGS/memory/BUGS — appends only, dedup by exact line, invalid lines"
  say "           kept in inbox/merged/ prefixed '! invalid:'; runs alone, no scaffold"
}

# MIGRATE/WANT_OPENCODE are consumed by lib/check.sh and lib/opencode.sh, which
# init.sh sources below — shellcheck sees them as unused here.
# shellcheck disable=SC2034
while [ $# -gt 0 ]; do
  case "$1" in
    --tier|--dir|--lang)
      [ $# -ge 2 ] || { echo "init.sh: $1 needs a value" >&2; usage; exit 1; }
      case "$1" in
        --tier) TIER="$2" ;;
        --dir) DIR="$2" ;;
        --lang) LANG_OPT="$2" ;;
      esac
      shift 2 ;;
    --yes) ASSUME_YES=1; shift ;;
    --todo) WANT_TODO=1; shift ;;
    --migrate) MIGRATE=1; shift ;;
    --index) WANT_INDEX=1; shift ;;
    --bundle) WANT_BUNDLE=1; shift ;;
    --opencode) WANT_OPENCODE=1; shift ;;
    --check) CHECK=1; shift ;;
    --status) STATUS=1; shift ;;
    --quiet) QUIET=1; shift ;;
    --json) JSON=1; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    --merge) MERGE=1; shift ;;
    --gc) GC=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "unknown arg: $1" >&2; usage; exit 1 ;;
  esac
done

case "$TIER" in
  auto|1|2|3) ;;
  *) echo "init.sh: invalid --tier '$TIER' (auto|1|2|3)" >&2; exit 1 ;;
esac
case "$LANG_OPT" in
  auto|pt|en) ;;
  *) echo "init.sh: invalid --lang '$LANG_OPT' (auto|pt|en)" >&2; exit 1 ;;
esac
# --check never prompts: on a tier 1-2 tie it reports against the multi-session tier.
if [ "$CHECK" = 1 ]; then ASSUME_YES=1; fi
if [ "$STATUS" = 1 ]; then ASSUME_YES=1; fi
if [ "$DRY_RUN" = 1 ] && [ "$CHECK" = 1 ]; then
  echo "init.sh: --dry-run and --check are mutually exclusive" >&2
  exit 1
fi
if [ "$STATUS" = 1 ] && [ "$CHECK" = 1 ]; then
  echo "init.sh: --status and --check are mutually exclusive" >&2
  exit 1
fi
# --dry-run never prompts and never touches the project.
if [ "$DRY_RUN" = 1 ]; then ASSUME_YES=1; fi
# --merge is autonomous: it only consolidates the inbox and exits — no scaffold,
# no stamps, no tier detection, no carrier work.
if [ "$MERGE" = 1 ] && { [ "$CHECK" = 1 ] || [ "$STATUS" = 1 ] || [ "$DRY_RUN" = 1 ]; }; then
  echo "init.sh: --merge runs on its own (no --check/--status/--dry-run)" >&2
  exit 1
fi
if [ "$MERGE" = 1 ]; then ASSUME_YES=1; fi
# --gc is autonomous too. The one exception is --gc --dry-run, which lists what
# it would do without writing anything.
if [ "$GC" = 1 ] && [ "$DRY_RUN" != 1 ] \
   && { [ "$CHECK" = 1 ] || [ "$STATUS" = 1 ] || [ "$MERGE" = 1 ]; }; then
  echo "init.sh: --gc runs on its own (no --check/--status/--merge; --gc --dry-run is allowed)" >&2
  exit 1
fi
if [ "$GC" = 1 ]; then ASSUME_YES=1; fi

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
SKILL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [ "$LANG_N" = "en" ]; then TPL="$SKILL_DIR/templates.en"; else TPL="$SKILL_DIR/templates"; fi
CTX="${CONTEXTO_DIR:-$DIR/.claude/context}"
TODAY="$(date +%F)"
# P1.2: the opencode carrier lives in lib/opencode.sh, --check/--status/--dry-run
# in lib/check.sh — both sourced unconditionally (the dispatch below calls into
# them; fill_opencode and check_format also serve the normal path). Globals and
# shared functions resolve at call time, so sourcing early is safe.
source "$(dirname "${BASH_SOURCE[0]}")/lib/opencode.sh"
source "$(dirname "${BASH_SOURCE[0]}")/lib/check.sh"


# Auto-block labels follow the template language.
if [ "$LANG_N" = "en" ]; then
  L_GEN="generated on"; L_TOP="top level"; L_ACT="Action"; L_CMD="Command"
  L_TEST_ALL="Test (all)"; L_TEST_ONE="Test (single)"; L_RUN="Run"
  L_NO_COMMITS="(no commits)"; L_NO_GIT="(no git)"; L_HEAD="# Project"
  L_DATE="date"
  L_FILE="<file>"; L_FILES="<files>"
  L_IDX_HEAD="Code index (auto)"; L_IDX_TABLES="Tables"; L_IDX_FILES="files"; L_IDX_FUNCS="SQL functions"
  L_IDX_EDGE="Edge functions"; L_IDX_ROUTES="Routes"; L_IDX_RLS="rls"; L_IDX_NORLS="NO-RLS"
  L_IDX_EMPTY="(nothing detected: no migrations/*.sql, edge functions or routes)"
  L_BUNDLE_HEAD="<!-- Generated by the contexto skill (init.sh) — do not edit by hand: the truth lives in .claude/context/, and --check verifies this bundle. -->"
  L_BUNDLE_TITLE="Project context (mirror of .claude/context/)"
else
  L_GEN="gerado em"; L_TOP="primeiro nível"; L_ACT="Ação"; L_CMD="Comando"
  L_TEST_ALL="Teste (tudo)"; L_TEST_ONE="Teste (um só)"; L_RUN="Rodar"
  L_NO_COMMITS="(sem commits)"; L_NO_GIT="(sem git)"; L_HEAD="# Projeto"
  L_DATE="data"
  L_FILE="<arquivo>"; L_FILES="<arquivos>"
  L_IDX_HEAD="Índice do código (auto)"; L_IDX_TABLES="Tabelas"; L_IDX_FILES="arquivos"; L_IDX_FUNCS="Funções SQL"
  L_IDX_EDGE="Edge functions"; L_IDX_ROUTES="Rotas"; L_IDX_RLS="rls"; L_IDX_NORLS="SEM-RLS"
  L_IDX_EMPTY="(nada detectado: sem migrations/*.sql, edge functions ou rotas)"
  L_BUNDLE_HEAD="<!-- Gerado pela skill contexto (init.sh) — não editar à mão: a verdade está em .claude/context/, e o --check verifica este bundle. -->"
  L_BUNDLE_TITLE="Contexto do projeto (espelho de .claude/context/)"
fi

[ "$CHECK" = 1 ] || [ "$DRY_RUN" = 1 ] || mkdir -p "$CTX"   # --check/--dry-run write nothing, not even the directory

# --- --merge: consolidate the append-only inbox into LEARNINGS/memory/BUGS ---
# The only writer path for inbox content. Append-only on the destination (`>>`,
# never a rewrite — several writers may be appending while this runs). Lines are
# validated against the LEARNINGS entry format, deduped by exact line (against
# LEARNINGS/memory and within the batch), and a file whose lines are all valid
# or invalidated moves to inbox/merged/ — nothing is ever deleted.
do_merge() { # ctx
  local ctx="$1"
  local inbox="$ctx/inbox"
  local f line norm tag dest mt
  local nnew ndup ninv
  local -a files=()
  if [ -d "$inbox" ]; then
    shopt -s nullglob
    files=("$inbox"/*.md)
    shopt -u nullglob
  fi
  if [ "${#files[@]}" -eq 0 ]; then
    say "merged: nothing to merge (inbox empty or missing)"
    return 0
  fi
  mkdir -p "$inbox/merged"
  # Tier for the [bug] routing: an explicit --tier wins, else the LEARNINGS
  # frontmatter, else BUGS.md existing means 3.
  mt=""
  case "$TIER" in 1|2|3) mt="$TIER" ;; esac
  if [ -z "$mt" ] && [ -f "$ctx/LEARNINGS.md" ]; then
    mt="$(awk '/^tier: / { print substr($0, 7); exit }' "$ctx/LEARNINGS.md")"
  fi
  case "$mt" in 3) mt=3 ;; *) mt=2 ;; esac
  # Dedup table: normalized lines already in LEARNINGS.md and memory/*.md
  # (mawk-safe: no split("", …), which mawk does not populate).
  local seen="$ctx/.merge-seen.$$"
  : > "$seen"
  awk '{ gsub(/[ \t]+/, " "); sub(/^ /, ""); sub(/ $/, ""); if (length($0)) print }' "$ctx/LEARNINGS.md" >> "$seen" 2>/dev/null || true
  for f in "$ctx"/memory/*.md; do
    [ -f "$f" ] || continue
    awk '{ gsub(/[ \t]+/, " "); sub(/^ /, ""); sub(/ $/, ""); if (length($0)) print }' "$f" >> "$seen"
  done
  for f in "${files[@]}"; do
    nnew=0; ndup=0; ninv=0
    local invalid="$inbox/merged/.invalid.$$"
    : > "$invalid"
    while IFS= read -r line || [ -n "$line" ]; do
      norm="$(printf '%s' "$line" | awk '{ gsub(/[ \t]+/, " "); sub(/^ /, ""); sub(/ $/, ""); if (length($0)) print }')"
      [ -n "$norm" ] || continue
      if ! printf '%s' "$norm" | grep -qE '^- \[[0-9]{4}-[0-9]{2}-[0-9]{2}\] \[[^]]+\] .'; then
        printf '! invalid: %s\n' "$norm" >> "$invalid"
        ninv=$((ninv + 1))
        continue
      fi
      # Verdict is desirable, not blocking: an unmerged candidate is a finding
      # someone else confirmed, so it goes in with a warning.
      if ! printf '%s' "$norm" | grep -qE '^- \[[0-9]{4}-[0-9]{2}-[0-9]{2}\] \[[^]]+\] \[(✓|✗|↻)'; then
        say "unchecked: $norm"
      fi
      if grep -qFxe "$norm" "$seen"; then
        ndup=$((ndup + 1))
        continue
      fi
      tag="$(printf '%s' "$norm" | sed -E 's/^- \[[0-9]{4}-[0-9]{2}-[0-9]{2}\] \[([^]]+)\].*/\1/')"
      dest="$ctx/LEARNINGS.md"
      # Tag with a live pointer in ## Long-term memory → the hot line belongs
      # to its memory file, verbatim format.
      if [ -n "$tag" ] && [ -f "$ctx/LEARNINGS.md" ] \
         && grep -qF "→ memory/$tag.md" "$ctx/LEARNINGS.md" && [ -f "$ctx/memory/$tag.md" ]; then
        dest="$ctx/memory/$tag.md"
      elif [ "$tag" = "bug" ] && [ "$mt" -ge 3 ] && [ -f "$ctx/BUGS.md" ]; then
        dest="$ctx/BUGS.md"
      fi
      if [ ! -f "$dest" ]; then
        # No LEARNINGS.md (tier 1 or hand-removed): never invent the destination.
        printf '! invalid: %s\n' "$norm" >> "$invalid"
        say "merged: no destination for line (kept as invalid): $norm"
        ninv=$((ninv + 1))
        continue
      fi
      printf '%s\n' "$norm" >> "$dest"
      printf '%s\n' "$norm" >> "$seen"
      nnew=$((nnew + 1))
    done < "$f"
    # The processed file moves to inbox/merged/ under the same name: verbatim
    # when everything was valid, otherwise holding only the "! invalid:" lines.
    if [ -s "$invalid" ]; then
      mv -f "$invalid" "$f"
    else
      rm -f "$invalid"
    fi
    mv -f "$f" "$inbox/merged/"
    say "merged: $((nnew + ndup + ninv)) entries ($nnew new, $ndup dup, $ninv invalid) from ${f##*/}"
  done
  rm -f "$seen"
  if [ -f "$ctx/LEARNINGS.md" ]; then
    local nb
    nb="$(awk '/<!-- auto:start/{s=1} !s{n++} /<!-- auto:end/{s=0} END{print n+0}' "$ctx/LEARNINGS.md")"
    if [ "${nb:-0}" -gt 100 ]; then
      say "check: hint: LEARNINGS.md over budget (${nb:-0}/100) — merge ran anyway; trimming is --check's job"
    fi
  fi
}

if [ "$MERGE" = 1 ]; then
  do_merge "$CTX"
  exit 0
fi

# --- --gc: verbatim garbage collection of LEARNINGS.md ---
# Prunes without ever rewriting text (summarizing is the model's job, not the
# script's). Three operations, in this order, one file per run:
#   1. dedup exact duplicate lines (after trim) — keeps the first;
#   2. promote the fullest tag (> 8 entries) whole to memory/<tag>.md, leaving
#      one pointer under ## Long-term memory;
#   3. archive stale [↻ date] entries (date older than 180 days) to
#      memory/archived.md.
# [✓] and [✗] entries are NEVER removed by age — only stale [↻]. Writes to
# LEARNINGS.md go through tmp+mv in the same directory (same atomic pattern as
# stamp_frontmatter); moves into memory/ are appends; a single
# LEARNINGS.md.bak-gc backup is written before any change.
GC_ARCHIVE_DAYS=180
GC_PROMOTE_MAX=8

# Days since YYYY-MM-DD (epochs from UTC so the math is timezone-stable).
gc_days_since() { # date
  echo $(( ( $(date -u -d "$1" +%s 2>/dev/null || echo 0) - $(date -u -d "$TODAY" +%s) ) / 86400 ))
}

# Extracts the tag of an entry line ("[big]" of "- [date] [big] ...").
gc_tag_of() { # line
  printf '%s' "$1" | sed -E 's/^- \[[0-9]{4}-[0-9]{2}-[0-9]{2}\] \[([^]]+)\].*/\1/'
}

do_gc() { # ctx dry
  local ctx="$1" dry="$2"
  local l="$ctx/LEARNINGS.md"
  local tmp norm prev line tag tagbest tagcount gist ndup ddays
  local -a tags=() counts=()
  [ -f "$l" ] || { say "gc: no LEARNINGS.md — nothing to do"; return 0; }

  # 1. Dedup exact duplicates (after trim): keep the first occurrence, report
  #    each dropped line on stderr. Only ENTRY lines are deduplicated — the
  #    frontmatter delimiters (---), headers and blank lines are structure and
  #    must never collapse. Runs first so the tag count below sees the
  #    deduplicated file.
  ndup="$(awk '{ n=$0; gsub(/[ \t]+/, " ", n); sub(/^ /, "", n); sub(/ $/, "", n); if (n ~ /^- \[[0-9]{4}-[0-9]{2}-[0-9]{2}\] \[[^]]+\]/) { if (n in seen) n_++; seen[n]=1 } } END { print n_+0 }' "$l")"
  if [ "$dry" != 1 ] && [ "$ndup" -gt 0 ]; then
    tmp="$(mktemp "${l%/*}/.gc.XXXXXX")"
    awk '{ n=$0; gsub(/[ \t]+/, " ", n); sub(/^ /, "", n); sub(/ $/, "", n); if (n ~ /^- \[[0-9]{4}-[0-9]{2}-[0-9]{2}\] \[[^]]+\]/) { if (n in seen) { print "gc: dup: " n > "/dev/stderr"; next }; seen[n]=1 } print }' "$l" > "$tmp"
    chmod 644 "$tmp" 2>/dev/null || true
    mv -f "$tmp" "$l"
    say "gc: dedup $ndup lines"
  fi

  # Count entries per tag: every entry line (checked or not) counts for the tag,
  # pointers don't. Only the hottest tag is promoted, so the gesture stays
  # auditable. The tag is the SECOND bracket — the first holds the date, and a
  # naive first match turns every entry into a one-entry tag of its own.
  local countsfile="$ctx/.gc-counts.$$"
  awk '
    /^- \[[0-9]{4}-[0-9]{2}-[0-9]{2}\] \[[^]]+\]/ \
      && !/→ memory\// {
        line = $0
        sub(/^- \[[0-9]{4}-[0-9]{2}-[0-9]{2}\] /, "", line)
        match(line, /\[[^]]+\]/)
        print substr(line, RSTART+1, RLENGTH-2)
      }
  ' "$l" | sort | uniq -c | awk '{ print $2 "\t" $1 }' > "$countsfile"
  while IFS=$'\t' read -r tag tagcount; do
    [ -n "$tag" ] || continue
    tags+=("$tag"); counts+=("$tagcount")
  done < "$countsfile"
  rm -f "$countsfile"
  tagbest=""; tagcount=0
  for i in "${!tags[@]}"; do
    if [ "${counts[$i]}" -gt "$tagcount" ]; then
      tagcount="${counts[$i]}"; tagbest="${tags[$i]}"
    fi
  done

  if [ "$dry" = 1 ]; then
    [ "$ndup" -gt 0 ] && say "gc: would dedup $ndup lines"
    if [ -n "$tagbest" ] && [ "$tagcount" -gt "$GC_PROMOTE_MAX" ]; then
      say "gc: would promote: $tagbest ($tagcount entries)"
    fi
    local narch=0
    while IFS= read -r line; do
      [ -n "$line" ] || continue
      ddays="$(gc_days_since "$(printf '%s' "$line" | sed -E 's/^- \[([0-9]{4}-[0-9]{2}-[0-9]{2})\].*/\1/')" )"
      [ "${ddays:-0}" -le -"$GC_ARCHIVE_DAYS" ] && narch=$((narch + 1))
    done <<EOF
$(awk '/\[↻ [0-9]{4}-[0-9]{2}-[0-9]{2}\]/ && !/→ memory\//' "$l")
EOF
    [ "$narch" -gt 0 ] && say "gc: would archive $narch [↻] entries"
    if [ "$ndup" = 0 ] && { [ -z "$tagbest" ] || [ "$tagcount" -le "$GC_PROMOTE_MAX" ]; } && [ "$narch" = 0 ]; then
      say "gc: nothing to do"
    fi
    return 0
  fi

  # Backup before any change: one file, overwritten by the next gc.
  cp -f "$l" "${l}.bak-gc"

  # 2. Promote the fullest tag (one per run): the whole tag block moves verbatim
  #    to memory/<tag>.md and one pointer stays in LEARNINGS.md.
  if [ -n "$tagbest" ] && [ "$tagcount" -gt "$GC_PROMOTE_MAX" ]; then
    mkdir -p "$ctx/memory"
    tmp="$(mktemp "${l%/*}/.gc.XXXXXX")"
    local moved=0
    while IFS= read -r line; do
      norm="$(printf '%s' "$line" | awk '{ gsub(/[ \t]+/, " "); sub(/^ /, ""); sub(/ $/, ""); print }')"
      if [ -n "$norm" ] && [ "$(gc_tag_of "$norm")" = "$tagbest" ] \
         && printf '%s' "$norm" | grep -qE '^- \[[0-9]{4}-[0-9]{2}-[0-9]{2}\] \[' \
         && ! printf '%s' "$norm" | grep -qF '→ memory/'; then
        printf '%s\n' "$norm" >> "$ctx/memory/$tagbest.md"
        moved=$((moved + 1))
        continue
      fi
      printf '%s\n' "$line"
    done < "$l" > "$tmp"
    # Pointer: today's date, entry count, gist = first fact truncated to 80.
    local pointer gist
    gist="$(awk -v t="$tagbest" '
      $0 ~ "^- \\[[0-9]{4}-[0-9]{2}-[0-9]{2}\\] \\[" t "\\]" && !/→ memory\// { sub(/^- \[[^]]*\] \[[^]]*\] /, ""); print; exit }
    ' "$l" | cut -c1-80)"
    # After the sweep the lines are gone from tmp — count them from the memory
    # file instead of trusting the in-loop arithmetic.
    moved="$(grep -cE "^- \[[0-9]{4}-[0-9]{2}-[0-9]{2}\] \[$tagbest\]" "$ctx/memory/$tagbest.md" || true)"
    pointer="- [$TODAY] [$tagbest] → memory/$tagbest.md — $moved entries: $gist"
    # Replace or append the pointer under ## Long-term memory.
    if grep -qF "→ memory/$tagbest.md" "$tmp"; then
      awk -v p="$pointer" '
        index($0, "→ memory/" TAG) { print p; next } { print }' TAG="$tagbest" "$tmp" > "$tmp.new"
      mv -f "$tmp.new" "$tmp"
    elif grep -q "^## Long-term memory" "$tmp"; then
      awk -v p="$pointer" '
        /^## Long-term memory/ { print; print ""; print p; skipnext=1; next }
        skipnext && /^$/ { skipnext=0; next }
        { print }' "$tmp" > "$tmp.new"
      mv -f "$tmp.new" "$tmp"
    else
      printf '\n%s\n\n%s\n' "## Long-term memory" "$pointer" >> "$tmp"
    fi
    chmod 644 "$tmp" 2>/dev/null || true
    mv -f "$tmp" "$l"
    say "gc: promoted [$tagbest] → memory/$tagbest.md ($moved entries)"
  fi

  # 3. Archive stale [↻ date] entries: date older than 180 days moves verbatim
  #    to memory/archived.md. [✓]/[✗] are never touched by age.
  local narch=0
  tmp="$(mktemp "${l%/*}/.gc.XXXXXX")"
  while IFS= read -r line; do
    norm="$(printf '%s' "$line" | awk '{ gsub(/[ \t]+/, " "); sub(/^ /, ""); sub(/ $/, ""); print }')"
    if [ -n "$norm" ] && printf '%s' "$norm" | grep -qE '^- \[[0-9]{4}-[0-9]{2}-[0-9]{2}\] .*\[↻ [0-9]{4}-[0-9]{2}-[0-9]{2}\]' \
       && ! printf '%s' "$norm" | grep -qF '→ memory/'; then
      ddays="$(gc_days_since "$(printf '%s' "$norm" | sed -E 's/^- \[([0-9]{4}-[0-9]{2}-[0-9]{2})\].*/\1/')")"
      if [ "${ddays:-0}" -le -"$GC_ARCHIVE_DAYS" ]; then
        mkdir -p "$ctx/memory"
        printf '%s\n' "$norm" >> "$ctx/memory/archived.md"
        say "gc: archive: $norm"
        narch=$((narch + 1))
        continue
      fi
    fi
    printf '%s\n' "$line"
  done < "$l" > "$tmp"
  if [ "$narch" -gt 0 ]; then
    chmod 644 "$tmp" 2>/dev/null || true
    mv -f "$tmp" "$l"
    say "gc: archived $narch [↻] entries"
  else
    rm -f "$tmp"
  fi

  # Clean summary when every operation was a no-op.
  if [ "$ndup" = 0 ] && { [ -z "$tagbest" ] || [ "$tagcount" -le "$GC_PROMOTE_MAX" ]; } && [ "$narch" = 0 ]; then
    say "gc: nothing to do"
  fi
}

if [ "$GC" = 1 ]; then
  do_gc "$CTX" "$DRY_RUN"
  exit 0
fi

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

# Editor/script backups are noise: they would inflate the file count, the MAP
# listing and the code index. Matched on the basename only.
NOISE_RE='(^|/)[^/]*\.bak[^/]*$|(^|/)[^/]*\.orig$|(^|/)[^/]*~$'
skip_noise() { # name
  case "$1" in
    *.bak*|*.orig|*~) return 0 ;;
  esac
  return 1
}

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
  # pnpm / uv / Nx / Turbo workspaces (P2.1): the marker file alone is the signal.
  [ -f "$DIR/pnpm-workspace.yaml" ] && return 0
  [ -f "$DIR/nx.json" ] && return 0
  [ -f "$DIR/turbo.json" ] && return 0
  if [ -f "$DIR/pyproject.toml" ]; then
    grep -q '\[tool.uv.workspace\]' "$DIR/pyproject.toml" 2>/dev/null && return 0
  fi
  [ -f "$DIR/Cargo.toml" ] && grep -q '\[workspace\]' "$DIR/Cargo.toml" 2>/dev/null && return 0
  return 1
}

resolve_tier() {
  local t="$TIER" n mono=0
  is_monorepo && mono=1
  n="$(nfiles | tr -d ' ')"
  case "$t" in
    1|2|3) echo "$t"; return ;;
  esac
  if [ "$mono" = 1 ] || [ "${n:-0}" -gt 200 ]; then echo 3; return; fi
  if [ "${n:-0}" -ge 20 ]; then echo 2; return; fi
  # <20 files: break the tie by duration. An explicit CONTEXTO_ASSUME_MULTISESSAO
  # answers the question outright and wins over git; 2+ commit days means the work
  # already spans sessions.
  if [ "$ASSUME" = "1" ]; then echo 2; return; fi
  if [ "$ASSUME" = "0" ]; then echo 1; return; fi
  if multi_day; then echo "git history spans 2+ days → multi-session" >&2; echo 2; return; fi
  if [ -t 0 ] && [ "$ASSUME_YES" != 1 ]; then
    read -r -p "will this last more than one session? (y/n) " r
    [ "$r" = "y" ] && echo 2 || echo 1
    return
  fi
  # No prompt available (agent/CI without a TTY, or --yes): default to the
  # multi-session tier. Quietly returning 1 used to drop STATUS/LEARNINGS on
  # projects that do span sessions — the case this skill exists for.
  [ "$QUIET" = 1 ] || echo "no TTY: tier 1-2 tie resolved to 2 (multi-session default); force one-shot with --tier 1 or CONTEXTO_ASSUME_MULTISESSAO=0" >&2
  echo 2
}

TIER_N="$(resolve_tier)"
[ "$QUIET" = 1 ] || [ "$JSON" = 1 ] || say "tier=$TIER_N lang=$LANG_N dir=$DIR"

copy_missing() { # src dst
  if [ -f "$2" ]; then return 0; fi
  cp "$1" "$2"
  say "created: ${2##*/}"
}

# Tier changes are accumulated instead of printed per file: six lines saying
# "tier: 2 → 3" hide the one thing that changed. Pairs are kept separately, so
# a mixed run still prints one line per pair.
TIER_FROM=""
TIER_TO=""
TIER_COUNT=0
flush_tier() {
  [ -n "$TIER_FROM" ] || return 0
  [ "$QUIET" = 1 ] || say "tier: $TIER_FROM → $TIER_TO ($TIER_COUNT files)"
  TIER_FROM=""
  TIER_TO=""
  TIER_COUNT=0
}

# Never touches `active:` — a re-run must not deactivate an ongoing TODO.
# Fresh TODO.md copies already ship with `active: false` from the template.
# No `sed -i` here: BSD/macOS sed takes the script as the backup suffix and aborts.
stamp_frontmatter() { # file tier
  local f="$1" t="$2" tmp old
  old="$(awk '/^tier: / { print substr($0, 7); exit }' "$f")"
  grep -q "^updated: $TODAY\$" "$f" && grep -q "^tier: $t\$" "$f" && return 0
  tmp="$(mktemp "${f%/*}/.init.XXXXXX")"
  if ! sed -e "s/^updated: .*/updated: $TODAY/" -e "s/^tier: .*/tier: $t/" "$f" > "$tmp"; then
    rm -f "$tmp"; return 1
  fi
  chmod 644 "$tmp" 2>/dev/null || true
  mv -f "$tmp" "$f"   # atomic same-directory rename
  if [ -n "$old" ] && [ "$old" != "$t" ]; then
    if [ "$TIER_FROM" = "$old" ] && [ "$TIER_TO" = "$t" ]; then
      TIER_COUNT=$((TIER_COUNT + 1))
    else
      flush_tier
      TIER_FROM="$old"
      TIER_TO="$t"
      TIER_COUNT=1
    fi
  fi
}

# P1.5: `updated:` used to be re-stamped on every run, so it measured "did
# init.sh run today", not freshness. It now re-stamps only when the file's
# manual body changed: the body (outside frontmatter and auto blocks) is hashed
# and compared against the value recorded on the previous run. The state lives
# in a scratchpad file, deliberately OUTSIDE the repo — a state file inside
# .claude/context/ would appear in the MAP listing (`ls "$CTX"`), in every
# project diff and in the bundle mirror. First run with no record stamps
# everything (accepted one-time cost). `checked:` keeps the old behavior.
# Keyed by the FULL path (basename alone would collide between same-named
# projects in different parents); a wiped /tmp just re-stamps once.
UPDATED_STATE="${TMPDIR:-/tmp}/contexto-updated-hash-$(printf '%s' "$DIR" | cksum | cut -d' ' -f1)"

manual_hash() { # file -> "inode size" from cksum over the manual body
  awk '
    NR == 1 && $0 == "---" { fm = 1; next }
    fm && $0 == "---" { fm = 0; next }
    fm { next }
    /<!-- auto:start/{s=1;next} /<!-- auto:end/{s=0;next} !s' "$1" | cksum
}

stamp_manual() { # file tier
  local f="$1" t="$2" h rec key
  h="$(manual_hash "$f")"
  key="${f#"$CTX"/}"
  rec=""
  [ -f "$UPDATED_STATE" ] \
    && rec="$(awk -v k="$key" -F '\t' '$1 == k { print $2; exit }' "$UPDATED_STATE")"
  # Same manual body and same tier as the recorded run: keep the stamps as they
  # are — `updated:` keeps its date even across days without a human edit.
  # Never short-circuit on a freshly re-scaffolded file: its body hash equals
  # the template's (the hash excludes frontmatter), so a stale scratchpad entry
  # would leave the `updated: YYYY-MM-DD` placeholder unstamped.
  if [ -n "$rec" ] && [ "$rec" = "$h" ] && grep -q "^tier: $t\$" "$f" \
     && ! grep -q '^updated: YYYY-MM-DD$' "$f"; then
    return 0
  fi
  stamp_frontmatter "$f" "$t" || return 1
  # Record the hash this run stamped for. Rewrite the one key atomically enough
  # for the scaffold's level of concurrency (no locks elsewhere either).
  if [ -f "$UPDATED_STATE" ] || mkdir -p "${UPDATED_STATE%/*}" 2>/dev/null; then
    { [ ! -f "$UPDATED_STATE" ] \
        || awk -v k="$key" -F '\t' '$1 != k' "$UPDATED_STATE" || true; } \
      > "$UPDATED_STATE.new" 2>/dev/null
    printf '%s\t%s\n' "$key" "$h" >> "$UPDATED_STATE.new"
    mv -f "$UPDATED_STATE.new" "$UPDATED_STATE" 2>/dev/null || rm -f "$UPDATED_STATE.new"
  fi
}

# Stamp checked: updates the `checked:` field in frontmatter of context files.
# Called from the normal init path only — --check is read-only and never writes.
stamp_checked() { # ctx_dir
  local ctx="$1" f tmp
  for f in "$ctx"/MAP.md "$ctx"/STATUS.md "$ctx"/TODO.md "$ctx"/LEARNINGS.md "$ctx"/BUGS.md "$ctx"/WORKFLOW.md; do
    [ -f "$f" ] || continue
    grep -q "^checked: $TODAY\$" "$f" && continue
    tmp="$(mktemp "${f%/*}/.init.XXXXXX")"
    if grep -q '^checked:' "$f"; then
      # single anchor: replace the existing line (never insert a second one)
      sed "s/^checked: .*/checked: $TODAY/" "$f" > "$tmp" || { rm -f "$tmp"; continue; }
    elif grep -q '^updated: ' "$f"; then
      sed "/^updated: /a checked: $TODAY" "$f" > "$tmp" || { rm -f "$tmp"; continue; }
    else
      rm -f "$tmp"; continue
    fi
    chmod 644 "$tmp" 2>/dev/null || true
    mv -f "$tmp" "$f"   # atomic same-directory rename
  done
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

unbalanced() { # file start end
  echo "skipped ${1##*/}: unbalanced $2/$3 — fix the markers by hand; the file was NOT touched" >&2
}

# Replaces the auto block in the file with stdin content.
replace_auto() { # file
  local f="$1" tmp
  if ! markers_balanced "$f" "<!-- auto:start -->" "<!-- auto:end -->"; then
    cat > /dev/null   # drain stdin: an unread pipe would SIGPIPE the producer
    unbalanced "$f" "<!-- auto:start -->" "<!-- auto:end -->"
    return 0
  fi
  tmp="$(mktemp "${TMPDIR:-/tmp}/init.XXXXXX")"
  cat > "$tmp.body"
  awk -v body="$tmp.body" '
    /<!-- auto:start -->/ { print; while ((getline line < body) > 0) print line; close(body); skip=1; next }
    /<!-- auto:end -->/ { skip=0 }
    !skip { print }
  ' "$f" > "$tmp.new"
  mv "$tmp.new" "$f"
  rm -f "$tmp" "$tmp.body"
}

git_block() {
  echo "$L_DATE: $TODAY"
  echo ""
  echo '```'
  if [ -n "$GIT_ROOT" ]; then
    [ "$GIT_ROOT" = "$DIR" ] || echo "repo: ${GIT_ROOT#"$DIR"/}/"
    # Short on purpose: the block is imported every session; `git log` has the rest.
    git -C "$GIT_ROOT" log --oneline -8 2>/dev/null || echo "$L_NO_COMMITS"
    echo "--- status ---"
    git -C "$GIT_ROOT" status --short 2>/dev/null | awk 'NR<=10 { print } END { if (NR > 10) print "... +" NR-10 }' || true
  else
    echo "$L_NO_GIT"
  fi
  echo '```'
}

# Picks a CMake configure preset for this host and prints
# "configure<TAB>build-cmd<TAB>test-cmd". python3 parses the JSON; prints nothing
# without python3 or a usable preset. Skips hidden presets and presets whose
# ${hostSystemName} condition (own or inherited) excludes this host.
cmake_preset_cmds() { # host-system-name
  command -v python3 >/dev/null 2>&1 || return 0
  python3 - "$DIR/CMakePresets.json" "$1" 2>/dev/null <<'EOF' || true
import json, sys
path, host = sys.argv[1], sys.argv[2]
d = json.load(open(path))
cfg = {p["name"]: p for p in d.get("configurePresets", [])}

def field(p, key, seen=()):
    if key in p:
        return p[key]
    inh = p.get("inherits", [])
    for parent in [inh] if isinstance(inh, str) else inh:
        if parent in cfg and parent not in seen:
            v = field(cfg[parent], key, seen + (parent,))
            if v is not None:
                return v
    return None

def host_ok(c):
    if not isinstance(c, dict) or c.get("lhs") != "${hostSystemName}":
        return True
    if c.get("type") == "equals":
        return c.get("rhs") == host
    if c.get("type") == "notEquals":
        return c.get("rhs") != host
    return True

for name, p in cfg.items():
    if p.get("hidden") or not host_ok(field(p, "condition")):
        continue
    bdir = (field(p, "binaryDir") or "build").replace("${sourceDir}/", "").replace("${presetName}", name)
    bld = next((b["name"] for b in d.get("buildPresets", [])
                if b.get("configurePreset") == name and not b.get("hidden")), None)
    tst = next((t["name"] for t in d.get("testPresets", [])
                if t.get("configurePreset") == name and not t.get("hidden")), None)
    build = "cmake --build --preset " + bld if bld else "cmake --build " + bdir + " -j"
    test = "ctest --preset " + tst if tst else "ctest --test-dir " + bdir + " --output-on-failure"
    print("cmake --preset " + name + "\t" + build + "\t" + test)
    break
EOF
}

cmake_cmds() { # fills build/test_all/lint of the caller (map_cmd_block)
  local host line="" cfg bcmd tcmd
  case "$(uname -s 2>/dev/null)" in
    Darwin) host="Darwin" ;;
    MINGW*|MSYS*|CYGWIN*) host="Windows" ;;
    *) host="Linux" ;;
  esac
  [ -f "$DIR/CMakePresets.json" ] && line="$(cmake_preset_cmds "$host")"
  if [ -n "$line" ]; then
    IFS=$'\t' read -r cfg bcmd tcmd <<< "$line"
    build="$cfg && $bcmd"
  else
    build="cmake -S . -B build && cmake --build build -j"
    tcmd="ctest --test-dir build --output-on-failure"
  fi
  # ctest only when some CMakeLists.txt registers tests.
  if [ -z "$test_all" ] && find "$DIR" -name CMakeLists.txt -not -path "$DIR/build*" -not -path "$DIR/.git/*" \
      -exec grep -Eqi 'enable_testing|add_test|include\(CTest\)' {} + 2>/dev/null; then
    test_all="$tcmd"
  fi
  if [ -z "$lint" ]; then
    [ -f "$DIR/.clang-format" ] && lint="clang-format -i $L_FILES"
    [ -f "$DIR/.gersemirc" ] && lint="${lint:+$lint · }gersemi -i CMakeLists.txt"
  fi
  return 0
}

# Build/output dirs and anything git-ignored stay out of the top-level listing.
# Output-dir names only count for directories with no tracked files, so
# source like build-aux/ or buildspec.json still shows up.
skip_top() { # name
  skip_noise "$1" && return 0
  case "$1" in
    .git|.claude|__pycache__|node_modules|.venv) return 0 ;;
    build*|out|dist|target)
      if [ -d "$DIR/$1" ]; then
        [ "$IN_GIT" = 1 ] || return 0
        [ -z "$(git -C "$DIR" ls-files -- "$1" 2>/dev/null | head -n 1)" ] && return 0
      fi ;;
  esac
  [ "$IN_GIT" = 1 ] && git -C "$DIR" check-ignore -q -- "$1" 2>/dev/null
}

map_cmd_block() {
  echo "$L_GEN: $TODAY"
  echo ""
  local build="" test_all="" test_one="" lint="" run="" row
  if [ -f "$DIR/package.json" ]; then
    if command -v jq >/dev/null 2>&1; then
      # jq's keys[] comes sorted (build, dev, …), so the first match has to win:
      # assigning unconditionally made `dev` be overwritten by `start`, while the
      # no-jq branch below prefers dev — the same project printed a different Run.
      for s in $(jq -r '.scripts // {} | keys[]' "$DIR/package.json" 2>/dev/null); do
        case "$s" in
          build) build="npm run build" ;;
          test) test_all="npm test" ;;
          lint) lint="npm run lint" ;;
          dev) [ -z "$run" ] && run="npm run dev" ;;
          start) [ -z "$run" ] && run="npm start" ;;
        esac
      done
    else
      grep -q '"build"' "$DIR/package.json" && build="npm run build"
      grep -q '"test"' "$DIR/package.json" && test_all="npm test"
      grep -q '"lint"' "$DIR/package.json" && lint="npm run lint"
      grep -q '"dev"' "$DIR/package.json" && run="npm run dev"
      grep -q '"start"' "$DIR/package.json" && [ -z "$run" ] && run="npm start"
    fi
  fi
  # CMake before Makefile: a root Makefile next to CMakeLists.txt is often an in-source build.
  [ -f "$DIR/CMakeLists.txt" ] && [ -z "$build" ] && cmake_cmds
  if [ -f "$DIR/Makefile" ] && [ -z "$build" ]; then
    if grep -Eq '^build:' "$DIR/Makefile"; then build="make build"
    elif grep -Eq '^all:' "$DIR/Makefile"; then build="make"
    fi
  fi
  [ -f "$DIR/Cargo.toml" ] && { [ -z "$build" ] && build="cargo build"; [ -z "$test_all" ] && test_all="cargo test"; }
  [ -f "$DIR/pyproject.toml" ] && [ -z "$test_all" ] && test_one="pytest -q $L_FILE" && test_all="pytest -q"
  # Undetected rows are left out; no table at all when nothing was detected.
  local -a rows=()
  [ -n "$build" ] && rows+=("| Build | $build |")
  [ -n "$test_all" ] && rows+=("| $L_TEST_ALL | $test_all |")
  [ -n "$test_one" ] && rows+=("| $L_TEST_ONE | $test_one |")
  [ -n "$lint" ] && rows+=("| Lint/format | $lint |")
  [ -n "$run" ] && rows+=("| $L_RUN | $run |")
  if [ "${#rows[@]}" -gt 0 ]; then
    echo "| $L_ACT | $L_CMD |"
    echo "|---|---|"
    for row in "${rows[@]}"; do echo "$row"; done
    echo ""
  fi
  echo "$L_TOP:"
  echo ""
  echo '```'
  IN_GIT=0
  git -C "$DIR" rev-parse --is-inside-work-tree >/dev/null 2>&1 && IN_GIT=1
  shopt -s nullglob
  for e in "$DIR"/*; do
    b="${e##*/}"
    # The scaffold's own instruction files are not project structure, and listing them
    # would make the block change on the very next run (the file is written after this
    # one) — a --check false positive.
    case "$b" in CLAUDE.md|AGENTS.md) continue ;; esac
    skip_top "$b" && continue
    printf '%s\n' "$b"
  done
  shopt -u nullglob
  echo '```'
}

# --- code index (opt-in: --index, then kept fresh on every run) ---
# A second auto block in MAP.md, `<!-- auto:start index -->`: where tables, SQL
# functions, edge functions and routes live, so a session finds them without a
# search. grep/awk only — never stale, never a graph to rebuild.
INDEX_START='<!-- auto:start index -->'
INDEX_END='<!-- auto:end index -->'

# --- context bundle (opt-in: --bundle, then kept fresh on every run) ---
# Harnesses that do not expand @imports (DSH reads AGENTS.md literally, opencode uses
# the `instructions` field) get the very files the import policy loads, verbatim.
# The truth stays in .claude/context/: this is a mirror, and --check verifies it.
BUNDLE_START='<!-- auto:start bundle -->'
BUNDLE_END='<!-- auto:end bundle -->'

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

bundle_body() { # tier
  local f
  while IFS= read -r f; do
    [ -f "$f" ] || continue
    printf '<!-- from %s -->\n\n' "${f#"$DIR"/}"
    cat "$f"
    printf '\n\n'
  done < <(wanted_sources "$1")
}

# Adds the block with --bundle; once present, every run refreshes it. Whatever the
# user wrote in AGENTS.md outside the block is never touched.
fill_bundle() { # tier
  local agents="$DIR/AGENTS.md" tmp
  if [ -f "$agents" ] && grep -qF "$BUNDLE_START" "$agents" && ! markers_balanced "$agents" "$BUNDLE_START" "$BUNDLE_END"; then
    unbalanced "$agents" "$BUNDLE_START" "$BUNDLE_END"
    return 0
  fi
  if ! grep -qF "$BUNDLE_START" "$agents" 2>/dev/null; then
    [ "$WANT_BUNDLE" = 1 ] || return 0
    if [ -f "$agents" ]; then
      printf '\n## %s\n\n%s\n%s\n' "$L_BUNDLE_TITLE" "$BUNDLE_START" "$BUNDLE_END" >> "$agents"
    else
      printf '%s\n\n## %s\n\n%s\n%s\n' "$L_BUNDLE_HEAD" "$L_BUNDLE_TITLE" "$BUNDLE_START" "$BUNDLE_END" > "$agents"
      say "created $agents"
    fi
  fi
  tmp="$(mktemp "${TMPDIR:-/tmp}/init.XXXXXX")"
  bundle_body "$1" > "$tmp.body"
  awk -v body="$tmp.body" -v s="$BUNDLE_START" -v e="$BUNDLE_END" '
    index($0, s) { print; while ((getline line < body) > 0) print line; close(body); skip = 1; next }
    index($0, e) { skip = 0 }
    !skip { print }
  ' "$agents" > "$tmp.new"
  mv "$tmp.new" "$agents"
  rm -f "$tmp" "$tmp.body"
}


# Source files, one relative path per line: tracked files in a repo, else find.
src_files() {
  local re d
  local -a prune=()
  re="(^|/)($(IFS='|'; echo "${SKIP_DIRS[*]}" | sed 's/\./\\./g')|dist|target|vendor)/"
  if [ "$IN_GIT_IDX" = 1 ]; then
    # tracked + new files not committed yet (never git-ignored ones)
    git -C "$DIR" ls-files --cached --others --exclude-standard 2>/dev/null | grep -Ev "($re)|($NOISE_RE)" || true
  else
    for d in "${SKIP_DIRS[@]}" dist target vendor; do prune+=(-name "$d" -o); done
    (cd "$DIR" && find . \( "${prune[@]}" -false \) -prune -o -type f \
      ! -name '*.bak*' ! -name '*.orig' ! -name '*~' -print 2>/dev/null | sed 's|^\./||')
  fi
}

# Prints at most $1 lines of stdin, then "… +N".
cap() { awk -v max="$1" 'NR <= max { print } END { if (NR > max) print "… +" NR - max }'; }

# SQL migrations: tables (first definition, RLS on?, policy count) and functions
# (last definition wins: a later migration redefines). Case-insensitive, POSIX awk.
sql_index() { # files...
  LC_ALL=C awk -v L_RLS="$L_IDX_RLS" -v L_NORLS="$L_IDX_NORLS" '
    function ident(s,   t) {
      sub(/^[ \t]*/, "", s)
      if (!match(s, /^[A-Za-z0-9_."]+/)) return ""
      t = tolower(substr(s, 1, RLENGTH)); gsub(/"/, "", t); sub(/^public\./, "", t)
      return t
    }
    function short(f,   n, p) { n = split(f, p, "/"); return p[n] }
    {
      l = tolower($0)
      if (pending && match(l, /^[ \t]*on[ \t]+/)) { pol[ident(substr($0, RSTART + RLENGTH))]++; pending = 0; next }
      if (match(l, /create[ \t]+(or[ \t]+replace[ \t]+)?function[ \t]+/)) {
        n = ident(substr($0, RSTART + RLENGTH)); if (n != "") { if (!(n in fn)) fo[++nf] = n; fn[n] = short(FILENAME) ":" FNR }
      } else if (match(l, /create[ \t]+table[ \t]+(if[ \t]+not[ \t]+exists[ \t]+)?/)) {
        n = ident(substr($0, RSTART + RLENGTH)); if (n != "" && !(n in tb)) { to[++nt] = n; tb[n] = short(FILENAME) ":" FNR }
      } else if (match(l, /create[ \t]+policy[ \t]/)) {
        # Name and target in one match: a policy name may itself contain " on "
        # (`create policy "select on own rows" on public.beta`) — matching the
        # first " on " attributed the count to a table that does not exist.
        if (match(l, /create[ \t]+policy[ \t]+("[^"]*"|[A-Za-z0-9_]+)[ \t]+on[ \t]+/)) pol[ident(substr($0, RSTART + RLENGTH))]++
        else pending = 1
      }
      # ALTER TABLE ... ENABLE|FORCE ROW LEVEL SECURITY, same line or the next.
      if (match(l, /alter[ \t]+table[ \t]+(if[ \t]+exists[ \t]+)?(only[ \t]+)?/)) {
        n = ident(substr($0, RSTART + RLENGTH))
        if (n != "") { alt = n
          if (l ~ /(enable|force)[ \t]+row[ \t]+level[ \t]+security/) { rls[alt] = 1; pg = 1 } }
      } else if (alt != "" && l ~ /^[ \t]*(enable|force)[ \t]+row[ \t]+level[ \t]+security/) {
        rls[alt] = 1; pg = 1
      }
    }
    END {
      for (n in pol) pg = 1
      # RLS/policy column only where the database has them (Postgres), not SQLite/D1.
      for (i = 1; i <= nt; i++) { n = to[i]
        if (pg) printf "T\t%s  %s %dp  %s\n", n, (n in rls) ? L_RLS : L_NORLS, pol[n], tb[n]
        else printf "T\t%s  %s\n", n, tb[n] }
      for (i = 1; i <= nf; i++) { n = fo[i]; printf "F\t%s  %s\n", n, fn[n] }
    }' "$@"
}

index_block() {
  local files sql edge routes code fsr out n f
  local -a sqlf=()
  IN_GIT_IDX=0
  git -C "$DIR" rev-parse --is-inside-work-tree >/dev/null 2>&1 && IN_GIT_IDX=1
  files="$(src_files)"
  echo "$L_GEN: $TODAY"

  # 1. Database: *.sql under a migrations/ dir, in name order (numbered).
  sql="$(printf '%s\n' "$files" | grep -E '(^|/)migrations/.*\.sql$' | sort || true)"
  if [ -n "$sql" ]; then
    while IFS= read -r f; do sqlf+=("$DIR/$f"); done <<< "$sql"
    out="$(sql_index "${sqlf[@]}")"
    n="$(printf '%s\n' "$sql" | wc -l | tr -d ' ')"
    echo ""
    echo "$L_IDX_TABLES ($(dirname "$(printf '%s\n' "$sql" | head -n 1)")/, $n $L_IDX_FILES):"
    printf '%s\n' "$out" | awk -F'\t' '$1 == "T" { print "- " $2 }' | cap 25
    if printf '%s\n' "$out" | grep -q '^F'; then
      echo "$L_IDX_FUNCS:"
      printf '%s\n' "$out" | awk -F'\t' '$1 == "F" { print "- " $2 }' | cap 25
    fi
  fi

  # 2. Edge/serverless functions: <supabase|netlify>/functions/<name>/index.* or the
  #    flat netlify form netlify/functions/<name>.*; each line carries file:line.
  edge="$(printf '%s\n' "$files" \
    | grep -E '^(supabase|netlify)/functions/[^_/][^/]*/index\.[jt]s$|^netlify/functions/[^_/][^/]*\.[jt]s$' \
    | sort -u || true)"
  if [ -n "$edge" ]; then
    echo ""
    echo "$L_IDX_EDGE:"
    printf '%s\n' "$edge" | awk '{
        n = split($0, p, "/"); name = p[n]
        if (name ~ /^index\./) name = p[n-1]; else sub(/\.[jt]s$/, "", name)
        print "- " name "  " $0 ":1"
      }' | cap 15
  fi

  # 3. Routes: React Router / route config `path:`, HTTP handlers (app.get('/x')),
  #    SvelteKit and Next.js app router by file path. Tests and stories skipped.
  code="$(printf '%s\n' "$files" | grep -E '\.(tsx?|jsx?|mjs)$' | grep -Ev '(\.test|\.spec|\.stories)\.|(^|/)(tests?|__tests__|e2e)/' || true)"
  routes=""
  if [ -n "$code" ]; then
    routes="$(cd "$DIR" && printf '%s\n' "$code" | tr '\n' '\0' | xargs -0 grep -HnE \
      "(<Route[^>]*[[:space:]]path=|^[[:space:]]+path=|[[:space:]{,]path:[[:space:]]*)[\"'][^\"']*[\"']|(app|router|api|route|server|fastify)\.(get|post|put|patch|delete|all)\([[:space:]]*[\"'\`]/" 2>/dev/null \
      | LC_ALL=C awk '{
          loc = $0; sub(/:[^:]*$/, "", loc)
          if (match(loc, /^[^:]*:[0-9]+/)) loc = substr(loc, 1, RLENGTH)
          line = $0; sub(/^[^:]*:[0-9]+:/, "", line)
          if (match(line, /\.(get|post|put|patch|delete|all)\([ \t]*["\047`]\/[^"\047`]*/)) {
            s = substr(line, RSTART + 1, RLENGTH - 1); m = toupper(substr(s, 1, index(s, "(") - 1))
            p = substr(s, index(s, "(") + 1); sub(/^[ \t]*["\047`]/, "", p); print m " " p "  " loc
          } else if (match(line, /path[ \t]*[:=][ \t]*\{?[ \t]*["\047][^"\047]*/)) {
            p = substr(line, RSTART, RLENGTH); sub(/^path[ \t]*[:=][ \t]*\{?[ \t]*["\047]/, "", p)
            if (p == "" || p == "*" || p ~ /^\./ || p ~ /\.[a-z]+$/) next
            print p "  " loc
          }
        }' || true)"
  fi
  fsr="$(printf '%s\n' "$files" | grep -E '(^|/)src/routes/(.*/)?\+(page\.svelte|server\.[jt]s)$|(^|/)app/(.*/)?(page|route)\.[jt]sx?$' \
    | awk '{
        # Leftmost match: a greedy ^.* anchors on the LAST "app" of the path,
        # which turned src/routes/(app)/+page.svelte into ")".
        if (!match($0, /(^|\/)(src\/routes|app)\//)) next
        p = "/" substr($0, RSTART + RLENGTH)
        sub(/\/[^\/]*$/, "", p); if (p == "") p = "/"
        print p "  " $0 ":1"
      }' || true)"
  routes="$(printf '%s\n%s\n' "$routes" "$fsr" | grep -v '^$' || true)"
  if [ -n "$routes" ]; then
    echo ""
    echo "$L_IDX_ROUTES:"
    printf '%s\n' "$routes" | awk '!seen[$0]++ { print "- " $0 }' | cap 30
  fi

  if [ -z "$sql$edge$routes" ]; then
    echo ""
    echo "$L_IDX_EMPTY"
  fi
}

# Adds the index block at the end of MAP.md with --index; once there, refreshes
# it on every run. Never touches the rest of the file.
fill_index() { # map
  local f="$1" tmp
  if grep -qF "$INDEX_START" "$f" && ! markers_balanced "$f" "$INDEX_START" "$INDEX_END"; then
    unbalanced "$f" "$INDEX_START" "$INDEX_END"
    return 0
  fi
  if ! grep -qF "$INDEX_START" "$f"; then
    [ "$WANT_INDEX" = 1 ] || return 0
    printf '\n## %s\n\n%s\n%s\n' "$L_IDX_HEAD" "$INDEX_START" "$INDEX_END" >> "$f"
  fi
  tmp="$(mktemp "${TMPDIR:-/tmp}/init.XXXXXX")"
  index_block > "$tmp.body"
  awk -v body="$tmp.body" -v s="$INDEX_START" -v e="$INDEX_END" '
    $0 == s { print; while ((getline line < body) > 0) print line; close(body); skip = 1; next }
    $0 == e { skip = 0 }
    !skip { print }
  ' "$f" > "$tmp.new"
  mv "$tmp.new" "$f"
  rm -f "$tmp" "$tmp.body"
}

ensure_claude_imports() { # tier
  local claude="$DIR/CLAUDE.md" t="$1" f
  local -a want=()
  while IFS= read -r f; do want+=("@${f#"$DIR"/}"); done < <(wanted_sources "$t")
  if [ ! -f "$claude" ]; then
    { echo "$L_HEAD"; echo ""; for w in "${want[@]}"; do echo "$w"; done; } > "$claude"
    say "created $claude"
    return
  fi
  for w in "${want[@]}"; do
    grep -qF "$w" "$claude" || echo "$w" >> "$claude"
  done
}











# --- files per tier ---
if [ "$CHECK" = 1 ]; then
  check_mode "$TIER_N" || exit 1
  exit 0
fi
if [ "$STATUS" = 1 ]; then
  status_mode "$TIER_N" || exit 1
  exit 0
fi
if [ "$DRY_RUN" = 1 ]; then
  dry_run_plan "$TIER_N"
  exit 0
fi

copy_missing "$TPL/MAP.md" "$CTX/MAP.md"
check_format "$CTX/MAP.md" "$TPL/MAP.md"
stamp_manual "$CTX/MAP.md" "$TIER_N"
map_cmd_block | replace_auto "$CTX/MAP.md"
fill_index "$CTX/MAP.md"

if [ "$TIER_N" -ge 2 ]; then
  copy_missing "$TPL/STATUS.md" "$CTX/STATUS.md"
  # TODO.md only on request: it is for a 3+ step task without an issue tracker.
  if [ "$WANT_TODO" = 1 ]; then copy_missing "$TPL/TODO.md" "$CTX/TODO.md"; fi
  copy_missing "$TPL/LEARNINGS.md" "$CTX/LEARNINGS.md"
  # Append-only inbox: writers that must not touch shared files (sessions,
  # subagents, other harnesses) drop one line each here; `init.sh --merge`
  # is the only path from it into LEARNINGS/memory/BUGS.
  if [ ! -d "$CTX/inbox" ]; then mkdir -p "$CTX/inbox"; say "created: inbox/"; fi
  for f in STATUS TODO LEARNINGS; do
    [ -f "$CTX/$f.md" ] || continue
    check_format "$CTX/$f.md" "$TPL/$f.md"
    stamp_manual "$CTX/$f.md" "$TIER_N"
  done
fi

# An existing STATUS.md is kept honest even when the tier drops to 1: the auto block is
# the script's, and leaving a stale date/git log there is worse than refreshing a file we
# already own. It is never created at tier 1 — copy_missing above is what creates it.
if [ -f "$CTX/STATUS.md" ]; then
  git_block | replace_auto "$CTX/STATUS.md"
fi

if [ "$TIER_N" -ge 3 ]; then
  copy_missing "$TPL/BUGS.md" "$CTX/BUGS.md"
  check_format "$CTX/BUGS.md" "$TPL/BUGS.md"
  stamp_manual "$CTX/BUGS.md" "$TIER_N"   # BUGS was the one file left unstamped
  # WORKFLOW.md only if the user already has a process — never create blank.
  if [ -f "$CTX/WORKFLOW.md" ]; then
    check_format "$CTX/WORKFLOW.md" "$TPL/WORKFLOW.md"
    stamp_manual "$CTX/WORKFLOW.md" "$TIER_N"
  fi
fi

ensure_claude_imports "$TIER_N"
fill_bundle "$TIER_N"
fill_opencode "$TIER_N"
stamp_checked "$CTX"   # normal path only: --check is read-only and never stamps

flush_tier
say "---"
say "created/verified in $CTX:"
ls "$CTX" 2>/dev/null || true
say "---"
# Name only what this run manages: at tier 1 there is no STATUS.md to fill.
if [ "$TIER_N" -ge 2 ]; then
  say "left blank to complete: MAP (flows), STATUS (state/next phase)"
else
  say "left blank to complete: MAP (flows)"
fi
if [ -f "$DIR/AGENTS.md" ] && grep -qF "$BUNDLE_START" "$DIR/AGENTS.md"; then
  say "bundle refreshed: AGENTS.md — for harnesses that do not expand @imports (DSH)"
fi
oc_conf="$(opencode_conf || true)"
if [ -n "$oc_conf" ] && grep -qF '.claude/context/' "$oc_conf" 2>/dev/null; then
  say "opencode carrier: $(basename "$oc_conf") instructions — opencode V2 ignores CLAUDE.md"
fi
# Report the REAL flag, not a guess: a re-run over an ongoing TODO used to
# print "active: false" while the file said true, which reads as if the script
# had just deactivated it (it never touches `active:` — see copy_missing).
if [ "$TIER_N" -ge 2 ] && [ -f "$CTX/TODO.md" ]; then
  if grep -qE '^active:[[:space:]]*true' "$CTX/TODO.md"; then
    say "TODO is active: true — set it back to false when the queue empties."
  else
    say "TODO is active: false — enable for a 3+ step task."
    if grep -qF "@.claude/context/TODO.md" "$DIR/CLAUDE.md" 2>/dev/null; then
      say "CLAUDE.md still imports TODO.md — drop that line while it is inactive."
    fi
  fi
elif [ "$TIER_N" -ge 2 ]; then
  say "no TODO.md — rerun with --todo for a 3+ step task without an issue tracker."
fi
