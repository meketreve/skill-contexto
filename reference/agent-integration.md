# Using the skill from a coordinator agent

A coordinator owns the project's **state** (`STATUS.md`, `TODO.md`, `MAP.md`); subagents and peer sessions borrow it. Every session and subagent writes its own findings (`LEARNINGS.md`, `BUGS.md`, `memory/<tag>.md`); the coordinator verifies and consolidates what becomes state. A subagent starts empty, so the brief still has to carry the memory that matters.

## Session start

1. If `.claude/context/` exists, do **not** recreate the files or re-stamp `updated:` just to
   "refresh" — that produces a diff with no new fact. Read the files that the carrier already
   imported.
2. If the context is missing and the task is multi-step, create it once (or `/contexto`):
   pick the tier, copy `templates/<lang>/<file>.md` to `.claude/context/<file>.md`, set the
   frontmatter and fill only the judgment sections (SKILL.md §1). A 1–2 tie goes to tier 2.
3. Load the skill once (`skill` tool, id `contexto`) or use the opencode tools
   `contexto_recall` / `contexto_brief` / `contexto_status` / `contexto_check` / `contexto_checked`.
4. **Read `checked:` timestamps** with `contexto_checked` to gauge freshness of each context file.
   Files showing `never checked` or stale dates (>7 days) need `contexto_check` before trusting.
5. Treat `MAP.md` and `STATUS.md` as claims from another session. When they contradict the
   repo, run `contexto_check` (or `scripts/check.sh --check`) and verify the cited path before acting.

## Before delegating

Search the project memory with the task's nouns, not the whole sentence. Paste the hits into
the brief. This is the one step the automatic recall cannot do: the plugin only knows files
that a tool already touched.

- opencode: `contexto_brief({ terms: ["marketplace", "reload"] })`
- other harnesses: `index.sh --dir "$PROJECT" -n 10 marketplace reload`
- what was already rejected: add `-x` (or `rejected: true`)

## Brief template (PT-BR, trim; do not decorate)

```text
Contexto já registrado (não re-explore; pode estar desatualizado — confira no arquivo):
<saída do contexto_brief/index.sh, ou "nada registrado">

Tarefa: <um parágrafo, com o ponto de entrada arquivo:linha>
Lane: <role> · <goal>
Arquivos que você pode editar: <lista exata>
Fora do escopo: <o que não tocar>

Restrições:
- não edite .claude/context/STATUS.md, TODO.md nem MAP.md — o head é dono deles
- LEARNINGS.md é o arquivo quente; memory/<tag>.md é o frio. Antes de grepar no escuro,
  use o recall (contexto_recall/index.sh); erro literal continua sendo grep em BUGS.md
- escreva seus achados você mesmo, fechando a linha com `— via <name>` (subagente: id do agente)
- claim antes de editar; renew se demorar; release ao terminar (quando houver crosstalk)
- no fim responda com: arquivos:linha, comando + resultado do verify, achados
```

For a peer session, the same skeleton plus `Lane` and the exact file list; the protocol is in
[`crosstalk.md`](crosstalk.md).

## After it returns

Read the final message, not the transcript. The subagent already wrote its own lines; verify before treating them as project state:

- re-run the stated verify; correct or mark what it disproved;
- short/broad fact -> keep its `LEARNINGS.md` line (or add one);
- long topic or a tag past ~6 lines -> its own `memory/<tag>.md` plus one pointer;
- literal error / broken build / reported bug -> its `BUGS.md` block;
- a rejected approach keeps `[✗]` forever.

A guess without a verify is a hypothesis, not a `[✓]` learning.

## Fan-out without collisions

Parallel workers appending to `LEARNINGS.md` interleave lines. In parallel, give each one its own `memory/<tag>.md`; the one-line `LEARNINGS` append is still allowed, and the coordinator settles interleaved or contradictory lines. Only the head writes `STATUS.md`, `TODO.md` and `MAP.md`: a lane or subagent never rewrites them, activates `TODO.md` or trims a budget.

## Close

Facts are written when they appear; the full handoff is on request, before `/clear`, or at
the end of a multi-step task:

1. `STATUS.md`: current state, next phase with entry point and `-> verify:`.
2. `TODO.md`: drop finished, keep half-done, set `active: false` when the queue empties.
3. `LEARNINGS.md`: this session's corrections/gotchas/decisions with verdicts; promote a
   whole tag to `memory/` instead of deleting.
4. `BUGS.md`: only the fixes that meet the rule, with the literal error.
5. `MAP.md`: paths that cost 2-3 searches, commands discovered.
6. Run `contexto_check` / `scripts/check.sh --check --quiet`; fix what you can touch in the
   files yourself — the script only reports.
7. After `check: ok`, set `checked:` to today's date in each context file yourself (the check
   never writes). Update `updated:` only on files whose content you actually changed.

## Concurrent sessions: head + lanes

Several chats can share one project. The shape is **one head + N lanes**: the head is the chat the user talks to; each lane owns an area. All may run the coordinator agent; the role is conversational, not config. Full protocol, message kinds, leases and close → [`crosstalk.md`](crosstalk.md); role list → [`roles.md`](roles.md).

- **Identity**: declare once with `crosstalk_status` (name, role from the pool, goal = lane, one-line summary). The declaration persists per project/session; names are unique.
- **Before editing or delegating**: `crosstalk_peers { overlap: ["exact/path"] }`, then `crosstalk_claim` on the exact paths. Renew while working, release when done; a refusal names the holder — wait or coordinate, never force silently.
- **Memory ownership**: only the head writes `STATUS`/`TODO`/`MAP`; any session or subagent writes `LEARNINGS`, `BUGS` and its own `memory/<tag>.md`, with `— via <name>`; claim a context file only while a dispute is real.
- **Opening a lane**: the head may spawn one with `crosstalk_spawn` (prompt + name/role/goal); the session runs on its own turn and its tab opens in the background. A human can still open one by hand with the same prompt. `crosstalk_close` ends a lane by id or name and releases its leases.
- **Closing**: a lane answers with diff + verify + findings and releases its claims; the head re-runs the verify, consolidates state and releases what is left.
- **Subagent or peer?** Short, disposable, no prior context → subagent. A lane with long context that keeps going → peer (`send`/`continue`).

Leases and presence are ephemeral: never write them to `LEARNINGS.md`, `memory/` or `BUGS.md`. Only sessions on the same app server see each other (tabs of one instance). Without the plugin, keep the normal flow.

## Anti-patterns

- Delegating without recall and without the forbidden-file list.
- Letting a subagent or lane edit `STATUS.md`, `TODO.md` or `MAP.md`.
- Repeating the whole crosstalk protocol in a peer brief instead of pointing to `reference/crosstalk.md`.
- Recreating the files or re-stamping `updated:` on every session "to be safe".
- Trusting `STATUS.md`/`MAP.md` over the code.
- Reading `memory/*.md` whole instead of searching it.
- Deleting a `[✗]` line, or trimming a `LEARNINGS` tag before promoting it.
