# Carrier reference (detail from SKILL.md §4)

This file contains the full carrier documentation moved from SKILL.md. A carrier is whatever makes the harness load `.claude/context/`; **you write it with `write`/`edit`** — no flag creates it.

---

## Import policy per harness

| Harness | Mechanism | Notes |
|---------|-----------|-------|
| **Claude Code** | `@path` imports in root `CLAUDE.md` | Expands imports automatically |
| **DSH** | Reads `AGENTS.md`/`CLAUDE.md` literally | Does **not** interpret `@path` — source: `dsh-agent-instructions` README |
| **opencode V2** | Reads `AGENTS.md` + `instructions` array in `opencode.json` | **Ignores `CLAUDE.md`** (tested on v2.3.0) |

---

## Carriers for opencode

Since opencode ignores `CLAUDE.md`, you need one of these carriers. Write it yourself, then let `check.sh` verify it sees the paths.

### 1. AGENTS.md block (mirror)

Add a block to `AGENTS.md` (create the file if it doesn't exist; append the section if it does):

```markdown
## Project context (mirror of .claude/context/)

<!-- auto:start bundle -->
<!-- from .claude/context/MAP.md -->
...contents of MAP.md...
<!-- from .claude/context/STATUS.md -->
...contents of STATUS.md...
<!-- auto:end bundle -->
```

- Contains the exact files the import policy loads, in order:
  - MAP always
  - STATUS + LEARNINGS at tier 2+
  - TODO while `active: true`
  - WORKFLOW if it exists
- Each file preceded by `<!-- from .claude/context/X.md -->`, contents copied verbatim.
- On create, add a header saying the truth lives in `.claude/context/` and `check.sh` verifies the bundle; on an existing `AGENTS.md`, only the block (and its heading) is yours — user text outside it is never touched.
- `check.sh` requires each wanted path to appear literally in `AGENTS.md`, so a path list also passes; the verbatim mirror is what a literal reader (DSH) can actually use.

### 2. `opencode.json` `instructions` array

Add the same file list to the `instructions` array of `opencode.json` (or `opencode.jsonc`):

```json
{
  "$schema": "https://opencode.ai/config.json",
  "instructions": [
    ".claude/context/MAP.md",
    ".claude/context/STATUS.md",
    ".claude/context/LEARNINGS.md"
  ]
}
```

- Edit the array, keep the rest of the file: comments in JSONC, key order, user entries.
- Paths are relative to the project root and must match the import policy for the tier.
- A backup (`cp opencode.json opencode.json.bak`) before a large edit is fine; `check.sh` ignores backups.
- **Pick one**: both carriers duplicate the same files in the prompt and cost tokens; `check.sh` warns when it sees both.

---

## Import policy summary

| File | Tier 1 | Tier 2+ | Tier 3 |
|------|--------|---------|--------|
| `MAP.md` | ✅ always | ✅ | ✅ |
| `STATUS.md` | ❌ | ✅ | ✅ |
| `LEARNINGS.md` | grep only | ✅ | ✅ |
| `TODO.md` | ❌ | active: true only | active: true only |
| `BUGS.md` | ❌ | ❌ | never imported (grep error text) |
| `WORKFLOW.md` | ❌ | ❌ | if exists |
| `memory/` | ❌ | never imported | never imported |

---

## Recall for non-imported files

- `BUGS.md`, `memory/*.md`, large `LEARNINGS*.md`: use `scripts/index.sh` before reading/grepping blind
- No args → table of contents (entries per section, verdict counts, line numbers)
- `index.sh TERM...` → matching **entries** (whole multi-line, one line each, newest first)
- `-x` → only `[✗]` (tried and rejected)
- `--brief` → paste-ready block for a subagent (`--budget` caps it)
- Printed fresh on every call, never saved → can't go stale
- Exact error text → `grep` on `BUGS.md`

---

## Cold tier: `memory/`

- Never imported, never bundled
- Only pointers live in `LEARNINGS.md` (which is imported)
- Accessed on demand via `index.sh`
- Promotion into `memory/` is a manual edit by the agent (SKILL.md §8), never a script run

---

## Windows paths

Run the read-only scripts through `scripts/win/ctx.mjs`:

```bash
node <skill>/scripts/win/ctx.mjs check.sh --tier auto --dir C:\repo
node <skill>/scripts/win/ctx.mjs index.sh --dir C:\repo marketplace reload
```

- Execs the script directly on POSIX, via WSL bash on Windows
- Translates Windows paths in arguments
- opencode plugin uses the same launcher, counts budget lines in JS
- There is no installer: copy `SKILL.md`, `reference/`, `templates/` and `scripts/` (plus `commands/` and `plugins/contexto` for opencode) into the harness skills dir, merging into the destination — never deleting it first (SKILL.md §10)
