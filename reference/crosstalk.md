# Concurrent sessions: head + lanes (crosstalk)

Coordination protocol for projects where several chats run at once. It assumes the optional
`opencode-crosstalk` plugin; without it nothing here applies and the normal flow continues.
Coordination state is **not** project memory: presence, leases and messages never go into
`LEARNINGS.md`, `memory/`, `BUGS.md` or `.claude/context/`.

## Shape

- **One head + N lanes.** The head is the chat the user talks to; each lane owns one area
  (a folder, a subsystem, a feature). All may run the same coordinator agent — the role is
  conversational, not a config rule.
- **The head opens lanes.** `crosstalk_spawn { prompt, name, role, goal }` creates a session
  in the project, declares its identity and sends the prompt as the first message; the tab
  opens in the background, so the head keeps its own turn. A human can still open one by hand
  (new chat, same prompt). `crosstalk_close { session }` ends a lane by id or name and
  releases the leases it still held.
- Lanes may talk to each other and to the head. The head is the merge point for project
  state, not a gatekeeper for memory.

## Spawning a lane

```text
crosstalk_spawn { prompt: "<brief>", name: "Hudson", role: "designer", goal: "HUD" }
```

The first prompt is the lane's brief: task, entry point, files it owns, gate. `name` must be
free on the channel; a taken one is refused before the session is created. The tab opens in
the background (no focus steal). End it with `crosstalk_close { session: "Hudson" }`; the
tool refuses to close your own session or the session that spawned you.

## Identity

Declare once, early:

```text
crosstalk_status { name: "Hudson", role: "designer", goal: "HUD", summary: "killfeed + arrow" }
```

- `name`: unique among the peers a session can see; a taken name is refused with the holder
  named. Letters, digits, spaces, `-`, `_`; it is a nickname, never a licence.
- `role`: a plugin pool seed when possible → fixed portrait and addressable via
  `send { role }`. A free-form role still works, but gets a random portrait and is not
  reachable by role. See [`roles.md`](roles.md).
- `goal`: the lane, not today's task. `summary`: one or two sentences, refreshed when the
  lane changes; the Hive panel shows it.
- Where it lives: the plugin persists the declaration in mesh storage keyed by project and
  `sessionID`. It survives plugin reload, app restart and compaction; `crosstalk_status`
  with no arguments returns your own record.
- The session title is not identity; the `sessionID` is. Renaming a chat changes nothing.

## Memory ownership

| File | Who writes | Rule |
|---|---|---|
| `STATUS.md`, `TODO.md`, `MAP.md` | only the head | lanes report; never rewrite |
| `LEARNINGS.md` | any session or subagent | one appended line, end with `— via <name>` |
| `memory/<tag>.md` | the tag owner | one tag, one session; do not edit another's tag |
| `BUGS.md` | whoever hit the bug | literal error block, no permission needed |

A lane writes what it found **when it finds it**; the head consolidates only what is project
state. In a `LEARNINGS.md` conflict, whoever closes the file wins (`git diff` first); claim
the context file for the 60 s of the append only if the dispute is real.

## Brief for a lane

Same skeleton as a subagent brief, plus the lane:

```text
Contexto já registrado (recall por termo, não re-explore):
<contexto_brief / index.sh --brief>

Tarefa: <um parágrafo, ponto de entrada arquivo:linha>
Lane: <role> · <goal>
Arquivos que você pode editar: <lista exata>        ← é o writeScope do claim
Fora do escopo: <o que não tocar>

Restrições:
- declare-se com crosstalk_status antes de começar (se você foi spawnado, a identidade já existe; atualize o summary)
- claim antes de editar; renew se demorar; release ao terminar
- não edite STATUS/TODO/MAP; LEARNINGS é linha única; sua tag é memory/<tag>.md
- no fim responda com: arquivos:linha, comando + resultado do verify, achados
```

The full PT-BR template lives in [`agent-integration.md`](agent-integration.md).

## Leases

- Before editing or delegating: `crosstalk_peers { overlap: ["exact/path"] }`. If a peer
  already holds the file, pick non-overlapping work or send one sentence.
- Before the first mutation: `crosstalk_claim { resources: [exact paths], note, ttlSeconds }`.
  No globs — list each file. A refusal names the holder and its remaining time: `crosstalk_wait`,
  negotiate, or change task; `force` only with the reason said aloud.
- `renew` while the task runs; `release` when it ends, stalls or fails.
- Claims cover code. A context file is claimed only during a real dispute, for a short TTL.

## Messages

- `send` with `to` (session id or declared name) or `role` (every peer with that role).
  Never broadcast work with `all: true`.
- `kind`: `request` expects an answer, `answer` closes it, `message` is an FYI, `decline`
  asks for no reply.
- `delivery`: `queue` waits for the target's turn to end; `steer` folds into it now.
- `continue` is `send` by exact session id, preserving the target's context.
- `inbox` reads mail; `heartbeat` is for long waits only — stop it when the peer answers.
- `send`/`continue` start a turn if the target is idle; a busy target queues or steers.

## Closing

1. Lane: answers with `answer` (diff, verify output, findings), releases its claims, updates
   its own memory tag, then `crosstalk_status { summary: "done: <result>" }`.
2. Head: re-runs the declared verify (the report is a claim, not a fact), promotes what is
   project state into `STATUS`/`TODO`, settles `LEARNINGS` conflicts, releases leftover claims.
3. Dead lane: an expired claim is free game; the head marks the `TODO` line as blocked and
   notes it in `STATUS`.
4. Ended lane: `crosstalk_close { session }` removes it and releases its leases — close a
   lane when its work is merged, not to free a name.

## Subagent or peer?

| Situation | Use |
|---|---|
| Short, isolated task with no prior context | subagent (`general` / `explore`) |
| The session already carries long lane context and keeps going | peer via `send` / `continue` |
| Disposable parallelism | subagent |
| Someone who must answer later, with their own memory | peer |
| Expensive diagnosis that already failed twice | `architect` (subagent) |

Rule: do not spawn a child for work a peer already owns; do not wake a peer for work a child
finishes in one turn.

## Anti-patterns

- Two sessions editing the same file without a claim.
- Broadcasting a task with `all: true`.
- Recording leases, presence or message ids in `LEARNINGS`/`memory/`.
- Letting a lane rewrite `STATUS.md`/`TODO.md`/`MAP.md`.
- Repeating the whole protocol in every brief instead of pointing here.
- Trusting the lane's report without re-running the verify.
