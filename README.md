# skill-contexto

Lean project memory in **3 tiers** for Claude Code and opencode. The **agent creates and fills** `.claude/context/` from the shipped templates; the scripts only read and validate — there is no scaffold or installer.

## Tiers

| Tier | When | Files |
|---|---|---|
| 1 | one-shot, <20 files | `MAP.md` |
| 2 | 20–200 files or 2+ sessions | + `STATUS.md`, `LEARNINGS.md`; `TODO.md` only while there is a queue |
| 3 | monorepo / team | + `BUGS.md` (always), `WORKFLOW.md` if adopted |

The tier comes from the file count (tool/build dirs skipped) and the monorepo shape (`packages/*/`, `apps/*/`, `"workspaces"` in `package.json`, `[workspace]` in `Cargo.toml`). On a tier 1–2 tie, commits on 2+ days mean multi-session; with no TTY (agent/CI) the tie goes to **tier 2**, the multi-session default — `CONTEXTO_ASSUME_MULTISESSAO=1`/`=0` forces it and beats git.

Detail in `reference/tiers.md`. Templates ship in PT-BR (`templates/`) and English (`templates.en/`).

## Quick use

The skill is instructions: read `SKILL.md`, then create the files yourself.

```bash
# create: copy templates/<lang>/<file>.md to .claude/context/<file>.md,
# set updated:/tier:/checked: and fill the manual sections.
scripts/check.sh --dir "$PWD" --tier auto     # read-only report; exit 1 on a problem
scripts/check.sh --status                     # one-line health
scripts/check.sh --json                       # machine-readable
scripts/index.sh --brief mercado              # paste-ready recall block for a subagent
scripts/index.sh --tag net --since 2026-01-01 --file 'src/net.*'   # structured filters
scripts/index.sh --full TERM...              # full summary text (default cuts at 160 bytes)
scripts/index.sh --stats                      # files/entries, verdicts, top tags, oldest, budget
```

`check.sh` never creates, overwrites or deletes. It reports missing tier files, over-budget manual parts, unbalanced markers, a placeholder `updated:`, a memory pointer that does not resolve, imports missing or off-policy, the TODO state, prose paths and whether opencode can see the context.

## Install (no script — copy the files)

The skill is a directory. Copy `SKILL.md`, `reference/`, `templates/`, `scripts/` (and, for opencode, `commands/` plus `plugins/contexto` if you want the plugin) into the harness skills dir:

| Harness | Skill path | Slash command | Notes |
|---|---|---|---|
| Claude Code | `~/.claude/skills/contexto/` | n/a (skill auto-triggers) | project-level: `.claude/skills/contexto/` |
| opencode | `~/.config/opencode/skills/contexto/` | `/context` + `/contexto` (`commands/context.md`, `commands/contexto.md` — aliases) | plugin → `~/.config/opencode/plugins/contexto`; restart opencode after copying |
| Other Agent Skills harnesses | `~/.agents/skills/contexto/` | — | any harness that discovers `SKILL.md` |

**Merge into the destination; never delete it first.** Update = copy over, keeping files the destination already has that you do not ship. `SKILL.md` carries `version:`, so a copy can be identified.

**Protecting the files from the harness.** The scripts never delete, but the agent's own `shell`/`edit` still can. Add a deny rule for recursive `rm` (opencode `permissions` array, Claude Code `permissions.deny`) and keep `.claude/context/` in git — recipe in `reference/permissions.md`.

**Windows.** There is normally no `bash` on a Windows PATH, so the skill ships a launcher, `scripts/win/ctx.mjs`, that runs the same bash scripts through WSL's bash (or `CONTEXTO_BASH`/`CONTEXTO_WSL_DISTRO`) and translates the Windows paths it passes:

```powershell
node "$HOME\.config\opencode\skills\contexto\scripts\win\ctx.mjs" check.sh --tier auto
node "$HOME\.config\opencode\skills\contexto\scripts\win\ctx.mjs" index.sh --dir D:\repos\app mercado
```

The opencode plugin uses the launcher too, and counts budget lines in JS, so recall, compaction and budget warnings work on Windows without `awk`.

## Loading the context in each harness

- **Claude Code** expands `@path` in `CLAUDE.md` — import `MAP.md`, `STATUS.md`/`LEARNINGS.md` (tier 2+), `TODO.md` while active, `WORKFLOW.md` if present. Never import `BUGS.md` or `memory/`.
- **DSH** does not interpret `@path`; it loads `AGENTS.md`/`CLAUDE.md` literally — mirror the same files into an `AGENTS.md` block.
- **opencode V2 ignores `CLAUDE.md`** (tested on v2.3.0). Put the same file list in an `AGENTS.md` block or in `opencode.json`'s `instructions`; pick one, or the prompt gets the same files twice. `check.sh` fails when the project shows opencode usage and neither carrier lists the paths.

Detail in `reference/carriers.md`.

## Using from a coordinator

`reference/agent-integration.md` has the contract: session start, recall with the task's terms before spawning or briefing, the PT-BR brief template, memory ownership between head and lanes, and the close/handoff. `reference/crosstalk.md` covers the head+lanes protocol when several chats share the project; `reference/roles.md` lists the role seeds. In opencode the plugin also exposes `contexto_recall` and `contexto_brief`, so the coordinator does not build a Windows/WSL path by hand; `contexto_status` and `contexto_check` cover the read-only hygiene.

No harness at all? The skill is pure bash + markdown. Clone it anywhere and use `check.sh`/`index.sh` directly.

## Layout

```
SKILL.md              # the skill: tiers, what goes in each file, recall, carriers, budgets, handoff, install
scripts/check.sh      # read-only validator: --check (default), --status, --dir/--tier/--lang, --quiet, --json
scripts/index.sh      # recall index: TOC, entry search, --tag/--since/--file filters, --stats
scripts/hook.sh       # agent hook payloads: recall by file, budget warning, compaction, subagent stop
scripts/win/ctx.mjs   # Windows launcher: runs those scripts through WSL (or CONTEXTO_BASH), translating paths
scripts/contexto      # unified CLI (~/.local/bin): check/status/index/hook/version
.githooks/pre-commit  # local checks mirroring CI (enable: git config core.hooksPath .githooks)
.github/workflows/lint.yml  # CI: shellcheck, sync checks, smoke tests, read-only check guards
templates/            # PT-BR: MAP STATUS TODO LEARNINGS (+ BUGS WORKFLOW for tier 3)
templates.en/         # English: same set
reference/tiers.md    # tiers, formats, imports, budgets (lazy load)
reference/budgets.md  # line ceilings and what counts
reference/carriers.md # CLAUDE.md imports, AGENTS.md bundle, opencode.json instructions
reference/hooks.md    # optional hooks: git (recommended) + agent hooks incl. compaction (opt-in)
reference/subagents.md # handing memory to a subagent, and taking its findings back
reference/agent-integration.md # coordinator contract + PT-BR subagent brief template
reference/crosstalk.md # head + lanes: identity, memory ownership, leases, briefs, close
reference/roles.md    # 10 default roles + the 46-seed pool
reference/permissions.md # deny rules so the harness itself cannot delete (opencode + Claude Code)
commands/context.md + contexto.md  # /context + /contexto for opencode (aliases, keep in sync)
plugins/opencode/     # opencode V2 plugin: recall, budget, compaction, native contexto_* tools
```

## Hooks

Git (recommended, zero deps, mirrors CI):

```bash
git config core.hooksPath .githooks
```

Agent hooks are opt-in per project — see `reference/hooks.md` (Claude Code `SessionStart` + `PreToolUse` + `PostToolUse` + `SubagentStop` + `PreCompact`; opencode uses `plugins/opencode`). Hooks remind and read; they never write judgment content.

## Conventions

- Frontmatter `updated/tier/checked` and the `<!-- auto:start -->` blocks are written by the agent; a block is optional, but keep its markers balanced.
- Budgets outside auto blocks: MAP/STATUS/TODO 60 lines, LEARNINGS 100, memory pointer list 15. `check.sh` names the 3 oldest dated lines when a file is over budget.
- One line per fact with tags: `- [2026-09-28] [pytest] fact — consequence`; tried/decided lines carry `[✓]` kept / `[✗]` rejected / `[↻ date]` superseded.
- `BUGS.md` is never imported — `grep` the error message, or use `scripts/index.sh` (`index.sh TERM...`, `-x` for what was rejected, `--brief` for a paste-ready block, `--tag/--since/--file` to filter, `--stats` for a health report).
- `memory/` (tier 2+) is the cold tier: a tag that outgrows `LEARNINGS.md` moves there whole, verdicts included, and leaves one pointer. Never imported; `check.sh` fails on a pointer that does not resolve.
- `gc` is an agent action, done verbatim: dedupe exact entry lines, promote the fullest tag to `memory/<tag>.md`, archive `[↻]` entries older than 180 days — never drop `[✓]`/`[✗]`. Detail in `SKILL.md` §8.
- Backups (`*.bak*`, `*.orig`, `*~`) are filtered from the file count and the prose-path check.
