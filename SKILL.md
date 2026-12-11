---
name: contexto
description: Project memory for multi-session work: create and maintain .claude/context/ (MAP, STATUS, LEARNINGS, TODO, BUGS), recall recorded learnings before acting or delegating, keep the files within budget, and close with a handoff. Use when starting or resuming a project, before spawning subagents, before /clear or compaction, when a context file contradicts the repo, or when the user asks o que já sabemos / montar ou atualizar contexto / passar o bastão. Skip one-shot edits.
license: MIT
version: 2.3.0
---

# Project memory (agent-owned)

**The model creates and fills the files — no scaffold script writes them.** `scripts/check.sh` only validates (read-only); `scripts/index.sh` and `scripts/hook.sh` only read. Detail lives in `reference/*.md`; load it when a one-liner is not enough.

## 1. Start: pick the tier, create the files

Tier rules and edge cases → `reference/tiers.md`:

| Tier | When | Files |
|---|---|---|
| 1 | <20 files, one-shot | `MAP.md` |
| 2 | 20–200, multi-session | `MAP.md`, `STATUS.md`, `LEARNINGS.md`; `TODO.md` only if there is a queue |
| 3 | >200, monorepo/team | tier 2 + `BUGS.md`; `WORKFLOW.md` if a process exists |

A 1–2 tie goes to 2 unless the user calls it one-shot. **Never create a file the tier doesn't call for.**

Create each file by copying `templates/<lang>/<file>.md` (PT-BR: `templates/`, EN: `templates.en/`) to `.claude/context/<file>.md`, then:

- frontmatter: `updated: <today YYYY-MM-DD>`, `tier: <n>`, `checked: <today>` (or drop `checked:`).
- fill every manual section with real content in the project's language — that is your job, not a script's.
- the `<!-- auto:start -->` / `<!-- auto:end -->` blocks are optional now: keep them balanced and fill them if useful, or delete both lines to disable the block.
- if a file already exists, edit it; never overwrite what a previous session wrote.

## 2. What goes in each file (judgment)

- `MAP.md`: commands and main flows, only what isn't obvious from names. `STATUS.md`: 2–4 lines of state + next phase with entry point and `→ verify:`. `TODO.md`: only while `active: true` — you own activating it.
- `LEARNINGS.md`: `- [YYYY-MM-DD] [tag] fact — consequence`; anything tried or decided carries `[✓]` kept / `[✗]` rejected (never delete) / `[↻ date]` superseded. **Write the line when the fact appears** — it is what survives compaction. In a project with lanes, close it with `— via <name>` (subagent: the agent id).
- `BUGS.md` (tier 3): the literal error message, so grep finds it.
- Trust: `MAP`/`STATUS` are claims, not truth — verify cited paths when they contradict the repo.

## 3. Recall (read-only)

Search the task's nouns **before** acting, delegating or grepping blind:

```bash
scripts/index.sh --dir "$PWD" TERM...                    # entries newest/score first
scripts/index.sh -x TERM...                              # only what was tried and rejected
scripts/index.sh --brief --budget 2400 TERM...           # paste-ready block for a subagent
scripts/index.sh --tag net --since 2026-01-01 --file 'src/net.*'   # structured filters
scripts/index.sh --full TERM...                          # full summary, no 160-byte cut
scripts/index.sh --stats [--json]                        # files/entries, verdicts, top tags, oldest, budget
```

No args = table of contents. Exact error text is still a job for `grep`.

## 4. Imports, carriers, budgets

- Imports: `MAP.md`; `STATUS.md`/`LEARNINGS.md` (tier 2+); `TODO.md` while active; `WORKFLOW.md` if present. Never import `BUGS.md` or `memory/`.
- Carriers — write them yourself (detail → `reference/carriers.md`): Claude Code expands `@path` in `CLAUDE.md`; **opencode V2 ignores `CLAUDE.md`** — put the same file list in an `AGENTS.md` block or in `opencode.json`'s `instructions`; DSH reads `AGENTS.md`/`CLAUDE.md` literally.
- Budgets outside auto blocks: MAP/STATUS/TODO 60 lines, LEARNINGS 100, memory pointers 15. Detail → `reference/budgets.md`.

## 5. Validation (read-only)

```bash
scripts/check.sh --dir "$PWD" --tier auto   # exit 1 on missing/over-budget/off-policy
scripts/check.sh --status                   # one line of health
scripts/check.sh --json                     # machine-readable
```

`check.sh` never creates or deletes. When it flags something, fix the file yourself.

## 6. Hooks (opt-in, never default)

A hook REMINDS or reads; it never writes judgment content. Git hook: `git config core.hooksPath .githooks`. opencode plugin: recall, budget warning, compaction instruction (read-only tools). Detail → `reference/hooks.md`.

## 7. Close (handoff)

Update incrementally as facts appear (§2); run the full handoff on request, at the end of a multi-step task, or before `/clear` — work from the conversation, don't re-explore:

1. `STATUS.md`: state + next phase (entry point, `→ verify:`), trim done past ~10 items.
2. `TODO.md`: drop finished, queue empty → `active: false`.
3. `LEARNINGS.md`: this session's facts with verdicts; over budget, promote a tag to `memory/` first.
4. `BUGS.md` (tier 3): literal error message.
5. `MAP.md`: paths that took >2–3 searches, commands discovered.

In a head+lanes project only the head runs this handoff; a lane closes its own part and reports. Don't commit unless asked. Finish with 3–5 lines: what was updated, next phase.

## 8. Long-term memory, merge, gc (you do it, verbatim)

- A tag past ~6–8 lines moves **whole** (verdicts included) to `memory/<tag>.md`, leaving one pointer `- [YYYY-MM-DD] [tag] → memory/<tag>.md — N entries: gist`. Never imported; recall via `index.sh`.
- Inbox (tier 2+, append-only): writers that must not touch shared files append to `.claude/context/inbox/<ts>-<writer>.md`; the coordinator reads them, dedupes exact entry lines, appends to LEARNINGS/`memory/`/BUGS, and removes the inbox files.
- gc: dedupe exact entry lines; promote the fullest tag; archive `[↻]` older than 180 days to `memory/archived.md`; **never** drop `[✓]`/`[✗]`. Work verbatim — do not summarize.

## 9. Subagents

A subagent sees nothing of this conversation and its transcript is not read back — hand memory over explicitly, both ways:

- **Before:** `index.sh` with the task's terms, paste the hits (`--brief` does it), forbid editing `STATUS.md`/`TODO.md`/`MAP.md`, name the entry point `file:line`, and ask it to **write** its own findings as `- [date] [tag] [verdict] fact — consequence — via <agent>`. For fan-out, give each subagent its own `memory/<tag>.md`.
- **After:** read the report, re-run the stated verify, and consolidate **project state** (`STATUS`/`TODO`/`MAP`). The subagent already wrote its own `LEARNINGS`/`BUGS`/`memory` lines; settle conflicts and correct what the verify disproved. A guess without a verify stays a hypothesis in the report — never a `[✓]` line.

Ready-to-paste coordinator contract and PT-BR brief → `reference/agent-integration.md`; full detail → `reference/subagents.md`.

## 10. Install (no script — copy the files)

The skill is a directory; there is no installer. Copy `SKILL.md`, `reference/`, `templates/`, `scripts/` (and, for opencode, `commands/` plus `plugins/contexto` if you want the plugin) into the harness skills dir:

- Claude Code: `~/.claude/skills/contexto/`
- opencode: `~/.config/opencode/skills/contexto/`
- agents: `~/.agents/skills/contexto/`

Merge into the destination; never delete it first. Update = copy over, keeping files the destination already has that you don't ship.

**The harness can still delete.** The scripts cannot (they only read; a `deny` for recursive `rm` in the harness closes the rest). Add the permission rule and keep `.claude/context/` in git — recipe in `reference/permissions.md`.

## 11. Concurrent sessions: head, lanes, memory ownership

Several chats can share a project. The recommended shape is **one head + N lanes**: the head is the chat the user talks to; each lane owns one area. All may run the same coordinator agent — it is a conversational role, not a config rule.

Identity comes from `crosstalk_status` (`name`, `role`, `goal`, `summary`), stored per project/session and kept across reloads and compaction. Names are unique; `role` should be one of the plugin's pool seeds; `goal` is the lane. Full protocol → [`reference/crosstalk.md`](reference/crosstalk.md); role list → [`reference/roles.md`](reference/roles.md).

Memory ownership (the part this skill enforces):

| File | Who writes |
|---|---|
| `STATUS.md`, `TODO.md`, `MAP.md` | only the head |
| `LEARNINGS.md` | any session/subagent, one appended line, `— via <name>` |
| `memory/<tag>.md` | the tag owner (one tag, one session) |
| `BUGS.md` | whoever hit the bug, literal error |

- Leases and presence are ephemeral: never write them to context. Claim exact paths before mutating code; claim a context file only while a dispute is real.
- The head opens lanes with `crosstalk_spawn` (prompt + name/role/goal): the new session runs on its own turn and its tab opens in the background. A human can still open one by hand with the same prompt. `crosstalk_close` ends a lane by id or name and releases its leases.
- The head closes the project: re-runs the lane's verify, promotes what changed `STATUS`/`TODO`, releases claims. A lane closes its own part and answers with diff + verify + findings; it never rewrites shared state.
- Subagent or peer? Short, disposable, no prior context → subagent. A lane with long context that keeps going → peer (`send`/`continue`).
