---
description: Create or refresh lean project context in 3 tiers (MAP/STATUS/TODO/LEARNINGS) — the agent writes the files
---

# /context — $ARGUMENTS

<!-- Alias of contexto.md (same instructions, English name). Keep both files in sync. -->

1. Pick the tier (`SKILL.md` §1, detail in `reference/tiers.md`): tier 1 <20 files → `MAP.md`; tier 2 20–200 files or multi-session → `MAP.md`, `STATUS.md`, `LEARNINGS.md` (+ `TODO.md` only with a queue); tier 3 monorepo/team → tier 2 + `BUGS.md` (+ `WORKFLOW.md` if a process exists). A 1–2 tie goes to tier 2 unless the user calls it one-shot.

2. Create each file by copying `templates/<lang>/<file>.md` (PT-BR: `templates/`, EN: `templates.en/`) to `.claude/context/<file>.md`. Set `updated: <today>`, `tier: <n>`, `checked: <today>` (or drop `checked:`). If a file already exists, edit it — never overwrite what a previous session wrote. Never create a file the tier doesn't call for.

3. Fill the manual sections with real content, in the project's language — that is the judgment part:
- `MAP.md`: `X → Y → Z` flows and non-obvious paths.
- `STATUS.md`: 2–4 lines of state + next phase with entry point and `→ verify:`.
- `TODO.md`: `active: true` only for a 3+ step task without a tracker.
- `LEARNINGS.md`: one line per fact `- [YYYY-MM-DD] [tag] fact — consequence`; tried/decided lines carry `[✓]` kept / `[✗]` rejected / `[↻ YYYY-MM-DD]` superseded.
- `BUGS.md` (tier 3): the literal error message, so grep finds it.

4. Carriers (`SKILL.md` §4, detail in `reference/carriers.md`): Claude Code expands `@path` in `CLAUDE.md`; **opencode V2 ignores `CLAUDE.md`** — write the same file list into an `AGENTS.md` block or `opencode.json`'s `instructions` (pick one); DSH reads `AGENTS.md` literally. Never import `BUGS.md` or `memory/`.

5. Budgets outside auto blocks: MAP/STATUS/TODO 60 lines, LEARNINGS 100, memory pointer list 15. `memory/` is cold storage: a tag past ~6–8 lines moves there whole, verdicts included, leaving one pointer.

6. Validate with the read-only checker: `scripts/check.sh --dir "$PWD" --tier auto` (exit 1 on a problem). It never writes — fix the file yourself. Then finish by listing what was created and what was left blank.

## Uso contínuo (não bootstrap)

Antes de delegar, rode `index.sh --brief TERM...` e cole o bloco no brief; na volta, confirme o verify e consolide o estado — a linha de memória quem escreve é quem achou; no fechamento, `check.sh --quiet`. O contrato completo está em `reference/agent-integration.md`. No opencode, o plugin expõe `contexto_recall`, `contexto_brief`, `contexto_status` e `contexto_check`.
