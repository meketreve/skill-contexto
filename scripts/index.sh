#!/usr/bin/env bash
# index.sh — compact, on-demand index of what the project learned (zero tokens to build).
# Usage: index.sh [--dir PROJECT] [-x] [-n N] [-l] [--brief] [--budget N] [--json] [TERM...]
#   no args   table of contents: entries per file and per section, with verdict counts
#   TERM...   entries whose WHOLE text (all its lines) matches, ranked by score:
#             more matched terms first; entries marked [✗] and entries whose file
#             name matches a term get a boost. Partial matches (fewer terms) still
#             show, ranked lower; a zero-score entry is never shown.
#   -x        only entries marked [✗] (tried and rejected)
#   -l        list every entry (same as a search that matches all), newest first
#   -n N      cap the listing (default 20; 0 = no cap)
#   --brief   paste-ready block for a subagent brief: the COMPLETE text of the top
#             entries within --budget characters (default 2400); the tail of a line
#             (the consequence) is never the first thing to go
#   --budget N  character budget for --brief (default 2400)
#   --json    single JSON object: {entries:[{date,file,line,section,verdict,summary,text}],...}
# Reads .claude/context/LEARNINGS*.md, BUGS*.md and memory/*.md — the long-term memory
# the import policy leaves out on purpose — plus .claude/context/inbox/*.md, the
# append-only candidates not yet consolidated by `init.sh --merge`: they are listed
# with an `inbox/…` file prefix (never counted toward any budget, never in a section
# TOC as settled content). Never writes anything: printed fresh on every
# call, so it can't go stale the way a saved index does.
# An entry is a `- [YYYY-MM-DD] …` bullet (with its continuation lines), any other top-level
# bullet, or a `## YYYY-MM-DD …` heading block (BUGS). Other headings are sections.
# Matching is case-insensitive and accent-folded (PT-BR + Latin-1): "decisao" matches
# "decisão" and vice versa, byte-wise so mawk and gawk agree under LC_ALL=C.
set -euo pipefail
# Byte semantics in every awk (mawk, gawk): same results everywhere, and cut() never splits UTF-8.
export LC_ALL=C

DIR="."
REJ=0
ALL=0
BRIEF=0
JSON=0
CAP=20
BUDGET=2400
TERMS=""

while [ $# -gt 0 ]; do
  case "$1" in
    --dir) DIR="${2:-.}"; shift 2 ;;
    -x) REJ=1; shift ;;
    -l) ALL=1; shift ;;
    --brief) BRIEF=1; shift ;;
    --budget) BUDGET="${2:-2400}"; shift 2 ;;
    --json) JSON=1; shift ;;
    -n) CAP="${2:-20}"; shift 2 ;;
    -h|--help) sed -e '2,/^set -euo/!d' -e '/^set -euo/d' -e 's/^# \{0,1\}//' "$0"; exit 0 ;;
    *) TERMS="$TERMS${TERMS:+ }$1"; shift ;;
  esac
done

case "$BUDGET" in
  ''|*[!0-9]*) echo "index.sh: --budget needs a number" >&2; exit 1 ;;
esac

if [ "$BRIEF" = 1 ] && [ -z "$TERMS" ] && [ "$REJ" != 1 ] && [ "$ALL" != 1 ]; then
  echo "index.sh: --brief needs at least one TERM (or -x/-l)" >&2
  exit 1
fi

CTX="$DIR/.claude/context"
shopt -s nullglob
FILES=("$CTX"/LEARNINGS*.md "$CTX"/BUGS*.md "$CTX"/memory/*.md "$CTX"/inbox/*.md)
shopt -u nullglob
if [ "${#FILES[@]}" -eq 0 ]; then
  echo "no LEARNINGS*.md, BUGS*.md, memory/*.md or inbox/*.md in $CTX" >&2
  exit 1
fi

MODE="toc"
{ [ -n "$TERMS" ] || [ "$REJ" = 1 ] || [ "$ALL" = 1 ] || [ "$BRIEF" = 1 ] || [ "$JSON" = 1 ]; } && MODE="list"

# One record per entry: date \t file:line \t section \t verdict \t summary \t text
# (text keeps its original case — folding happens at search time).
entries() {
  awk -v OFS='\t' '
    function flush() {
      if (kind != "") print (date == "" ? "0000-00-00" : date), fname ":" start, sect, verdict(text), summ, text
      kind = ""; text = ""
    }
    function verdict(t,   g) {
      # only in the leading [date] [tag] [verdict] run — a ✗ quoted later in the text is not one
      sub(/^- +/, "", t)
      while (match(t, /^\[[^]]*\] */)) {
        g = substr(t, 1, RLENGTH); sub(/ +$/, "", g)
        if (g == "[✗]" || g == "[✓]") return substr(g, 2, length(g) - 2)
        if (index(g, "[↻") == 1) return "↻"
        t = substr(t, RLENGTH + 1)
      }
      return ""
    }
    function summary(s,   b, e) {
      # leading [tags] stay; a **bold title** stands for the whole entry
      b = ""
      while (match(s, /^\[[^]]*\] */)) { b = b substr(s, 1, RLENGTH); s = substr(s, RLENGTH + 1) }
      if (substr(s, 1, 2) == "**") {
        e = index(substr(s, 3), "**")
        if (e > 0) s = substr(s, 3, e - 1)
      }
      return b s
    }
    FNR == 1 {
      flush()
      fname = FILENAME
      if (fname ~ /\/memory\//) { sub(/.*\/memory\//, "", fname); fname = "memory/" fname }
      else if (fname ~ /\/inbox\//) { sub(/.*\/inbox\//, "", fname); fname = "inbox/" fname }
      else sub(/.*\//, "", fname)
      sect = ""; inc = 0
    }
    /^<!--/ { inc = 1 }
    inc { if (/-->/) inc = 0; next }
    /^#+ / {
      flush()
      h = $0; sub(/^#+ +/, "", h)
      if ($0 ~ /^## [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]/) {
        kind = "head"; start = FNR; date = substr(h, 1, 10)
        s = substr(h, 11); sub(/^[ —–-]+/, "", s); summ = summary(s); text = h
      } else sect = h
      next
    }
    kind == "head" { text = text "\037" $0; next }
    /^- \[(AAAA|YYYY)-/ { flush(); next } # template placeholder, not an entry
    /^- / {
      flush()
      kind = "bullet"; start = FNR; s = substr($0, 3); date = ""
      if (s ~ /^\[[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]\]/) { date = substr(s, 2, 10); s = substr(s, 13); sub(/^ +/, "", s) }
      summ = summary(s); text = $0
      next
    }
    /^[ \t]*$/ { if (kind == "bullet") flush(); next }
    kind == "bullet" && /^[ \t]/ { text = text "\037" $0; next }
    { if (kind == "bullet") flush() }
    END { flush() }
  ' "${FILES[@]}"
}

if [ "$MODE" = "toc" ]; then
  entries | awk -F '\t' '
    BEGIN { split("✓ ✗ ↻", vs, " ") }
    { split($2, a, ":"); f = a[1]
      if (!(f in nf)) order[++nfiles] = f
      nf[f]++
      k = f SUBSEP $3
      if (!(k in ns)) { sorder[f, ++nsec[f]] = $3; sline[k] = a[2] }
      ns[k]++
      if ($4 != "") nv[k, $4]++ }
    END {
      for (i = 1; i <= nfiles; i++) {
        f = order[i]; print f " — " nf[f] " entries" (substr(f, 1, 6) == "inbox/" ? " (unmerged candidates)" : "")
        for (j = 1; j <= nsec[f]; j++) {
          s = sorder[f, j]; k = f SUBSEP s; v = ""
          for (m = 1; m <= 3; m++) { t = vs[m]; if (nv[k, t]) v = v (v == "" ? "" : " ") t nv[k, t] }
          printf "  L%-5s %s — %d%s\n", sline[k], (s == "" ? "(no section)" : s), ns[k], (v == "" ? "" : " (" v ")")
        }
      }
      if (nfiles == 0) print "no entries yet"
      print "search: index.sh TERM...   rejected: index.sh -x   all: index.sh -l"
    }'
  exit 0
fi

# Score an entry: 1 per matched term, +3 per term matched in the file name
# (a learnings line pointing at the file you are editing), +10 for a [✗] verdict
# (the tried-and-rejected fact is the most valuable thing a brief can carry).
# Input records keep the 6-field shape; field 7 (the verdict flag) is added here.
scored() {
  entries | awk -F '\t' -v terms="$TERMS" -v rej="$REJ" -v OFS='\t' '
    function fold(x,   i, n) {
      # lowercase + PT-BR/Latin-1 accent fold, byte-wise (mawk/gawk under LC_ALL=C):
      # used on both sides of the match, never on the text that gets displayed
      if (fa[1] == "") {
        split("á à â ã ä é è ê ë í ì î ï ó ò ô õ ö ú ù û ü ç ñ Á À Â Ã Ä É È Ê Ë Í Ì Î Ï Ó Ò Ô Õ Ö Ú Ù Û Ü Ç Ñ", fa, " ")
        split("a a a a a e e e e i i i i o o o o o u u u u c n a a a a a e e e e i i i i o o o o o u u u u c n", ta, " ")
      }
      x = tolower(x)
      for (i = 1; fa[i] != ""; i++) gsub(fa[i], ta[i], x)
      return x
    }
    BEGIN { nt = split(fold(terms), t, " ") }
    {
      v = $4; s = 0
      hay = $2 " " $6; gsub(/\037/, " ", hay)
      hay = fold(hay); pth = fold($2)
      for (i = 1; i <= nt; i++) {
        if (index(hay, t[i])) s++
        if (index(pth, t[i])) s += 3
      }
      if (nt > 0 && s == 0) next          # nothing matched: not a hit
      if (nt > 0 && v == "✗") s += 10     # boost after the filter: without terms
                                          # the listing must stay in date order
      # 6 original fields + score + verdict-flag for the -x filter downstream
      # ($6 keeps the unit separator: --brief splits the entry back into lines)
      print $0 "\t" s "\t" (v == "✗" ? 1 : 0)
    }'
}

# Every caller (plain list, --brief, --json) ranks the same way: score desc, then
# date desc. With no terms every score is 0 and the date decides — the old order.
ranked() {
  scored | sort -t "$(printf '\t')" -k7,7nr -k1,1r -s | awk -F '\t' -v rej="$REJ" '
    rej == 1 && $8 != 1 { next }
    { print }'
}

list_entries() {
  ranked | awk -F '\t' -v cap="$CAP" '
    function cut(s, w,   n, tail) {
      n = length(s)
      if (n <= w) return s
      # byte-based awk: back off so a multi-byte character is never split
      while (w > 0 && substr(s, w + 1, 1) ~ /^[\200-\277]/) w--
      # keep the TAIL (the consequence lives there), ellipsis marks the cut
      tail = w - 1
      while (tail > 0 && substr(s, n - tail, 1) ~ /^[\200-\277]/) tail--
      return substr(s, 1, w - tail - 1) "… " substr(s, n - tail)
    }
    { total++
      if (cap > 0 && total > cap) next
      d = ($1 == "0000-00-00" ? "          " : $1)
      s = $5; gsub(/\037/, " ", s)
      printf "%-26s %s  %s\n", $2, d, cut(s, 160) }
    END {
      if (total == 0) print "no entry matches"
      else if (cap > 0 && total > cap) print "… +" (total - cap) " more (-n 0 shows all)"
    }'
}

# --brief: the complete text of the top entries, within a total character budget
# (the subagent reads this instead of re-exploring). First line of each entry goes
# in whole; a continuation line that would blow the budget is kept but shortened
# in the middle (tail preserved). Budget 0 = unlimited.
list_entries_brief() {
  ranked | awk -F '\t' -v budget="$BUDGET" '
    function cutmid(s, w,   n, tail) {
      n = length(s)
      if (n <= w) return s
      while (w > 0 && substr(s, w + 1, 1) ~ /^[\200-\277]/) w--
      tail = w - 1
      while (tail > 0 && substr(s, n - tail, 1) ~ /^[\200-\277]/) tail--
      return substr(s, 1, w - tail - 1) "… " substr(s, n - tail)
    }
    BEGIN { total = 0 }
    {
      # the text keeps a unit separator between its original lines: one element
      # per line. The bullet marker is dropped (the brief adds its own "- ").
      n = split($6, L, "\037")
      sub(/^- /, "", L[1])
      # the text usually starts with its own date: avoid printing the date twice
      if (L[1] !~ /^\[?[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]\]?/) head = "- [" $1 "] " $2; else head = ""
      # the text usually starts with its own date (and carries its own verdict):
      # only add the header verdict when there is a header date to pair it with
      if ($4 != "" && head != "") head = head " [" $4 "]"
      sub(/^ /, "", head)
      # inbox candidates carry their own mark: the pointer names the file, not LEARNINGS.md
      if (index($2, "inbox/") == 1) head = (head == "" ? "[inbox]" : head " [inbox]")
      line1 = head " " L[1]
      cost = length(line1) + 1
      if (budget > 0 && total + cost > budget) {
        left = budget - total - 1
        if (left < 40) next
        print cutmid(line1, left); total = budget
        next
      }
      print line1; total += cost
      for (i = 2; i <= n; i++) {
        cost = length(L[i]) + 2
        if (budget > 0 && total + cost > budget) {
          left = budget - total - 3
          if (left < 20) nextfile
          print "  " cutmid(L[i], left); total = budget
          nextfile
        }
        print "  " L[i]; total += cost
      }
    }'
}

list_entries_json() {
  ranked | awk -F '\t' -v OFS='\t' '
    BEGIN { first = 1; print "{\"entries\":[" }
    { if (first) first = 0; else print ","
      # escape JSON (the unit separator in $6 goes back to a space)
      gsub(/\037/, " ", $6)
      gsub(/\\/, "\\\\", $0)
      gsub(/"/, "\\\"", $1); gsub(/"/, "\\\"", $2); gsub(/"/, "\\\"", $3)
      gsub(/"/, "\\\"", $4); gsub(/"/, "\\\"", $5); gsub(/"/, "\\\"", $6)
      iv = (index($2, "inbox/") == 1 ? "true" : "false")
      printf "{\"date\":\"%s\",\"file\":\"%s\",\"section\":\"%s\",\"verdict\":\"%s\",\"summary\":\"%s\",\"text\":\"%s\",\"inbox\":%s}", $1, $2, $3, $4, $5, $6, iv
    }
    END { if (first) print "]}"; else print "]}" }
  '
}

if [ "$JSON" = 1 ]; then
  list_entries_json
  exit 0
fi

if [ "$BRIEF" = 1 ]; then
  out="$(list_entries_brief)"
  echo "Recorded context (don't re-explore; it may be stale — verify in the file):"
  if [ -z "$out" ]; then
    echo "- nothing recorded"
  else
    printf '%s\n' "$out"
  fi
  exit 0
fi

list_entries
