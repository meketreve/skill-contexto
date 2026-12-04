---
name: contexto
description: Project memory for multi-session work: recall recorded learnings, bugs and decisions before acting or delegating; record findings as they appear; keep MAP/STATUS/TODO/LEARNINGS within budget; close with a handoff. Use when starting or resuming a project, before spawning subagents, before /clear or compaction, when a context file contradicts the repo, or when the user asks o que já sabemos / montar ou atualizar contexto / passar o bastão. Skip one-shot edits.
license: MIT
version: 1.7.0
---

# Tiered project context

Flow: **script first (zero tokens), model second (judgment only).** Each section ends with a pointer to `reference/*.md` — load it only when the section's one-liners are not enough.

## 1. Start or resume

```bash
<skill-dir>/scripts/init.sh --tier auto        # --dir PROJECT, --lang en, --todo, --yes
```

Auto-detects the tier (1 <20 files → `MAP.md`; 2 multi-session → +`STATUS.md`+`LEARNINGS.md`; 3 monorepo/team → +`BUGS.md`, `WORKFLOW.md` if a process exists; `TODO.md` only with `--todo`). Never create a file the tier doesn't call for. Tie rules, env overrides and edge cases → `reference/tiers.md`.

**Other modes:** `--check` (read-only, exit 1 on missing/stale/over-budget/off-policy, names the lines to cut), `--status` (one-line health), `--dry-run`, `--migrate` (old format), `--index` (code index block in MAP), `--bundle` (mirror into AGENTS.md for harnesses that don't interpret `@path`), `--opencode` (writes `instructions`, needs python3), `--merge` (consolidate the append-only inbox), `--gc` (autonomous verbatim prune: dedup exact lines, promote the fullest tag to `memory/`, archive stale `[↻]`; `--gc --dry-run` previews, `--gc` runs alone). What the script already fills (auto blocks, imports) → `reference/carriers.md`.

## 2. What the model fills in (only judgment)

Write in the project's language:

- `MAP.md`: main flows and whatever isn't obvious from names. `STATUS.md`: state in 2–4 lines + next phase with entry point. `TODO.md`: only while `active: true` — you own activating it.
- `LEARNINGS.md`: `- [YYYY-MM-DD] [tag] fact — consequence`; anything tried or decided carries a verdict `[✓]` / `[✗]` (never delete) / `[↻ date]`. **Write the line when the fact appears** — the file is what survives compaction.
- **Inbox (tier 2+, append-only):** writers that must not touch shared files append to `.claude/context/inbox/<ts>-<writer>.md`; the coordinator runs `init.sh --merge` to dedupe and append into LEARNINGS/`memory/<tag>.md`/BUGS.md; `--check` ignores the inbox.
- Long-term: a tag past ~6 lines moves verbatim to `memory/<tag>.md` with a one-line pointer in `LEARNINGS.md`. `memory/` is never imported — reached through `index.sh`.
- Trust: `MAP`/`STATUS` are claims, not truth — verify cited paths when the narrative contradicts the repo.

## 3. Recall (script first)

Search the task's nouns **before** acting, delegating or grepping blind:

```bash
index.sh --dir "$PWD" TERM...      # entries newest/score first
index.sh -x TERM...                # only what was tried and rejected
index.sh --brief --budget 2400 TERM...   # paste-ready block for a subagent
index.sh --tag net --since 2026-01-01 --file 'src/net.*'   # structured filters (combinable)
index.sh --stats [--json]          # global report: files/entries, verdicts, top tags, oldest, budget
```

Filters (`--tag`, `--since`, `--file`) apply before scoring and the `-n` cap. No args = table of contents. Exact error text is still a job for `grep`.

## 4. Imports and budgets

- Always imported: `MAP.md`; `STATUS.md` (tier 2+); `LEARNINGS.md` (tier 2+); `TODO.md` while active; `WORKFLOW.md` if it exists. Never: `BUGS.md` (grep it), `memory/` (cold tier).
- Budgets (outside auto blocks): manual-part budget (60/60/60/100 outside auto blocks, and 15 for the `LEARNINGS.md` memory pointer list). `--check` measures, names the 3 oldest lines to cut and the tag to promote — the decision stops being guesswork. Detail → `reference/budgets.md`.
- Carriers per harness: [CC] expands `@path`; opencode ignores `CLAUDE.md` (use `--bundle` or `--opencode`, pick one); DSH reads files literally (`--bundle`). Detail → `reference/carriers.md`.

## 5. Hooks (opt-in, never default)

A hook REMINDS or refreshes auto blocks — it never writes judgment content; agent hooks always exit 0. Git hook: `git config core.hooksPath .githooks`. opencode plugin: recall, budget warning, compaction instruction + native `contexto_*` tools (no write tool). Pitfalls: `event.system.push()` is the only vector the model obeys; a plugin edit needs a restart. Wire compaction hooks on long sessions. Detail → `reference/hooks.md`.

## 6. Close (handoff)

Incremental updates as facts appear (§2); the full handoff runs on request, at the end of a multi-step task, or before `/clear` — work from the conversation, don't re-explore:

1. `STATUS.md`: state + next phase (entry point, `→ verify:`), trim done past ~10 items.
2. `TODO.md`: drop finished, queue empty → `active: false`.
3. `LEARNINGS.md`: this session's facts with verdicts; over budget, promote a tag to `memory/` first.
4. `BUGS.md` (tier 3): literal error message, so grep finds it.
5. `MAP.md`: paths that took >2–3 searches, commands discovered.

Don't commit unless asked. Finish with 3–5 lines: what was updated, next phase.

## 7. Subagents

A subagent sees nothing of this conversation and its transcript is not read back — hand memory over explicitly, both ways:

- **Before:** `index.sh` with the task's terms, paste the hits (`--brief` does it), forbid editing `STATUS.md`/`TODO.md`/`MAP.md`, name the entry point `file:line`, ask for findings as `- [date] [tag] [verdict] fact — consequence`. For fan-out, give each subagent its own `memory/<tag>.md`.
- **After:** promote what holds — LEARNINGS (short/broad), `memory/<tag>.md` + pointer (long), BUGS.md (literal error). A subagent's guess is not a learning until you confirm it.

Ready-to-paste coordinator contract and PT-BR brief → `reference/agent-integration.md`; full detail → `reference/subagents.md`.
