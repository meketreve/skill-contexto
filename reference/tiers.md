# Tier reference (detail from SKILL.md §1)

This file contains the full tier documentation moved from SKILL.md to keep the skill file focused on the core contract.

---

## Tier detection

There is no scaffold script. The agent decides the tier and then creates the files by hand; `scripts/check.sh` resolves the same rules read-only, so you can see what it will validate before writing:

```bash
<skill-dir>/scripts/check.sh --dir PROJECT --tier auto --status
```

- `--dir PROJECT` points at the project (default `.`).
- `--tier auto|1|2|3` forces the tier the checks use (default: auto-detected with the rules below).
- `--lang auto|pt|en` only changes the language of the report labels; it does not copy templates. `CONTEXTO_LANG` is the default for that option.

Language of the files is your choice: PT-BR copies from `templates/`, English from `templates.en/`. Match the project's language (or the user's), not `$LANG` mechanically.

---

## Tier rules

| Tier | Files | Description |
|------|-------|-------------|
| **1 — light/one-shot** | `MAP.md` only | <20 files, one-shot tasks |
| **2 — medium/multi-session** | `MAP.md`, `STATUS.md`, `LEARNINGS.md`; `TODO.md` only while there is a queue | 20–200 files, multi-session |
| **3 — large/monorepo/team** | All tier 2 + `BUGS.md` (always), `WORKFLOW.md` (if process adopted); `TODO.md` only while there is a queue | >200 files, monorepo, team |

**No per-package TODO** — single project-wide TODO.md.

---

## Tier 1–2 tie resolution

- `CONTEXTO_ASSUME_MULTISESSAO=1` forces tier 2, `=0` forces tier 1; both win over git. `check.sh` reads the same variable, so the validator and the files agree.
- Commits on 2+ distinct days → tier 2.
- `check.sh` never prompts: with no TTY (agent/CI) or on a tie it reports against tier 2 with a warning on stderr:
  ```
  no TTY: tier 1-2 tie resolved to 2 (multi-session default); force one-shot with --tier 1 or CONTEXTO_ASSUME_MULTISESSAO=0
  ```
  A 1–2 tie goes to 2 unless the user calls the task one-shot.
- Invalid options: `--tier 7`, `--lang xx` → `check.sh` errors and exits 1; missing value → `usage` + exit 1.

---

## File creation rules

- Never create a file the tier doesn't call for. Deciding **not** to create is part of the job.
- Create a file by copying `templates/<lang>/<file>.md` to `.claude/context/<file>.md`, then:
  - set the frontmatter: `updated: <today YYYY-MM-DD>`, `tier: <n>`, `checked: <today>` (or drop `checked:`);
  - fill every manual section with real content in the project's language — the template comment is a prompt, not content;
  - keep `<!-- auto:start -->`…`<!-- auto:end -->` balanced if you keep the block, or delete both lines to disable it. The block no longer belongs to a script: if you keep it, you fill it.
- If a file already exists, **edit it**; never overwrite what a previous session wrote, and do not re-stamp `updated:` just to "refresh".
- Demoting a project to a lower tier does not mean deleting files: an extra `STATUS.md` is noted by `check.sh` (`STATUS.md exists but the detected tier is 1`), nothing is removed for you.

---

## File detection logic

`check.sh` counts files for tier resolution, skipping tool/build/agent dirs:
- `.git`, `_bmad`, `.agent`, `.claude`, `.wolf`, `node_modules`, `build`, `.cxx`, `__pycache__`, `.venv`
- Ignores editor/script backups (`*.bak*`, `*.orig`, `*~`)
- Inside a git repo it counts `git ls-files`; outside it walks the tree
- Detects monorepos: `packages/*/`, `apps/*/`, `workspaces` in `package.json`, `pnpm-workspace.yaml`, `nx.json`, `turbo.json`, `[tool.uv.workspace]`, `[workspace]` in `Cargo.toml`
- Uses git history for the tier 1–2 tie (commits on 2+ days)

---

## Tier-specific details

### Tier 1
- Minimal `MAP.md` only
- One-shot tasks, <20 files

### Tier 2
- Adds `STATUS.md` + `LEARNINGS.md`
- `TODO.md` only when there is a queue (3+ step task without an issue tracker); activate it by setting `active: true` yourself — `check.sh` only validates the state
- 20–200 files, multi-session

### Tier 3
- Always includes `BUGS.md`
- `WORKFLOW.md` if a process was adopted
- `TODO.md` only while there is a queue
- No per-package TODO — single project-wide TODO.md

---

## Migration

Old format (no frontmatter or missing auto block) is not rewritten by any script. `check.sh` reports what it sees — a placeholder `updated:` (`AAAA`/`YYYY`), an unbalanced auto block, an import that is missing — and never touches the file.

The agent migrates by editing:

1. add the frontmatter (`updated:`, `tier:`, `checked:`), keeping the existing text below it;
2. balance the `<!-- auto:start -->`/`<!-- auto:end -->` markers, or delete both lines to drop the block;
3. back up first if the edit replaces a lot: `cp FILE.md FILE.md.bak` — `check.sh` ignores `*.bak*`.

There is no `--migrate` flag; the same edit done by hand is the migration.
