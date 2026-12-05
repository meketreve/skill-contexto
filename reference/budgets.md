# Budget reference (detail from SKILL.md §4)

This file contains the full budget documentation moved from SKILL.md. The numbers below are the contract; `check.sh` reads the same limits and `tests/budgets.sh` keeps both in sync.

---

## Budget limits

| File | Limit | Notes |
|------|-------|-------|
| `STATUS.md` | 60 lines | |
| `TODO.md` | 60 lines | |
| `MAP.md` | 60 lines | |
| `LEARNINGS.md` | 100 lines | |
| Memory pointer list | 15 lines | Inside `LEARNINGS.md` under `## Long-term memory` |

**Counted outside `<!-- auto:start -->…<!-- auto:end -->` blocks** — the block keeps its own content and neither counts nor gets trimmed by hand. (`BUGS.md` and `WORKFLOW.md` have no budget in `check.sh`.)

---

## Measuring budget

```bash
# Manual count (lines outside auto blocks)
awk '/<!-- auto:start/{s=1} !s{n++} /<!-- auto:end/{s=0} END{print n+0}' FILE

# Or let the validator measure it for you (read-only)
<skill-dir>/scripts/check.sh --check
<skill-dir>/scripts/check.sh --json      # same data, machine-readable
```

`check.sh` never edits a file to get under budget — it reports the count and the hint, and the fix is yours.

---

## Over budget actions

| File | Action |
|------|--------|
| `LEARNINGS.md` | **Promote the whole tag to `memory/` first** (see §8 of SKILL.md) — only then summarize into 1 line or delete. `[✗]` lines are never deleted; they travel to `memory/` with their entry. A `[↻]` line left behind shrinks to its gist. |
| Other files (`STATUS`, `TODO`, `MAP`) | Summarize into 1 line or delete — `git log` is the source of truth. |

The mechanical half of gc is the agent's work, verbatim (there is no `--gc` flag and no `--dry-run` preview any more):

1. dedupe **exact** entry lines (same `- [date] [tag] …` line in both places);
2. promote the fullest tag — whole block, verdicts included — to `memory/<tag>.md`, leaving one pointer `- [YYYY-MM-DD] [tag] → memory/<tag>.md — N entries: gist`;
3. archive `[↻]` entries older than 180 days to `memory/archived.md`;
4. **never** drop a `[✓]` or `[✗]` line.

Migration note: v1.7's `--gc` archived `[↻]` entries into `memory/<tag>.md`; v2.0.0 uses one cold file, `memory/archived.md`. Moving the old `[↻]` blocks there is a one-time manual edit.

Summarizing the remaining lines still needs the model: work from the conversation, don't re-explore.

---

## `check.sh` over-budget behavior

`check.sh` does not just count — over budget it:
- lists the **oldest dated lines** to cut (`STATUS`/`TODO`/`MAP`);
- for `LEARNINGS.md`, names the **tag with the most entries** (from 3 up) to promote to `memory/`;
- exits 1, so a scripted check fails the same way a human would.

The decision stops being guesswork; writing the result is still yours.

---

## Budget counting details

- **Counted outside auto blocks only** — `<!-- auto:start -->`…`<!-- auto:end -->` content belongs to the block
- Auto blocks are **never trimmed by hand** — fill or drop the block, don't shave lines inside it
- `BUGS.md` and `WORKFLOW.md` have **no budget limit** in `check.sh`
- Memory pointer list has its own **15-line budget** (past it, merge topics into fewer files)

---

## Auto block markers

- `<!-- auto:start -->`…`<!-- auto:end -->` — main auto block (optional; fill it or delete both lines)
- `<!-- auto:start index -->`…`<!-- auto:end index -->` — code index block, written by the agent inside `MAP.md` when useful
- `<!-- auto:start bundle -->`…`<!-- auto:end bundle -->` — AGENTS.md carrier block, written by the agent (see `reference/carriers.md`)

**Unbalanced auto block (no `end`):** `check.sh` reports `unbalanced auto markers` and **does not touch the file**; the agent fixes the markers before editing anything else. Applies to all three block types.

---

## Measuring manually

```bash
# Count manual lines outside auto blocks
awk '/<!-- auto:start/{s=1} !s{n++} /<!-- auto:end/{s=0} END{print n+0}' FILE

# check.sh does this for you and exits 1 if over budget
<skill-dir>/scripts/check.sh --check --quiet
```
