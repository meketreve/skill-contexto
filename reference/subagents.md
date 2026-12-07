# Subagents

A subagent starts with a fresh context and cannot see the parent's transcript; its own transcript is not read by the parent either. Project memory does not reach it by itself — the skill has to hand it over, in both directions.

For the full coordinator contract (session start, recall before delegating, promotion, close), see [`agent-integration.md`](agent-integration.md).

## Before spawning

1. Turn the task into search terms and run `<skill-dir>/scripts/index.sh --dir PROJECT TERM...` — the task's nouns, the file it touches, the library involved. Paste the hits into the brief.
2. Say which context files the subagent must not edit (`STATUS.md`, `TODO.md`, `MAP.md` belong to the parent, which holds the whole session).
3. Ask it to **write** its findings in entry format itself, and to repeat them in the final message.

Brief template — trim, don't decorate:

```text
Context for this task, already recorded (don't re-explore it):
<index.sh output, or "nothing recorded">

Task: <one paragraph, naming the entry point file:line>

Constraints:
- don't edit .claude/context/STATUS.md, TODO.md or MAP.md — the parent owns them
- .claude/context/LEARNINGS.md is the hot file, .claude/context/memory/<tag>.md is cold;
  run scripts/index.sh <term> before grepping blind, and grep BUGS.md on the error text
- report what you changed (file:line), what you verified (command + result), and findings as
  `- [YYYY-MM-DD] [tag] [✓|✗] fact — consequence — via <agent>`; write them yourself —
  a long topic goes to .claude/context/memory/<tag>.md, a literal error to BUGS.md
```

## After it returns

Read the final message, not the transcript. The subagent already wrote its own lines: keep a `LEARNINGS.md` line for something broad or short, its own `memory/<tag>.md` plus a pointer for anything long, a `BUGS.md` block when it meets the rule (literal error). Re-run the stated verify and correct what it disproved — a guess without a verify is not a learning.

## Hooks that make it automatic

Both live in `scripts/hook.sh` and are wired in `reference/hooks.md`:

- `PreToolUse` fires inside subagents too, with `agent_id` in the input. The recall marker includes it, so a subagent gets the recall the parent already consumed.
- `SubagentStop` asks the subagent to write its findings before it dies, once per agent, only if it touched a file (internal agents never do). `additionalContext` continues the conversation instead of forcing a stop-block.

## Limits

- Parallel subagents editing `LEARNINGS.md` interleave lines. For fan-out, give each one its own `memory/<tag>.md` and let the parent merge the pointers.
- The parent is the only one that may close the session: a subagent never rewrites `STATUS.md` or trims a budget.
- Nothing here replaces validation: a subagent's pointer is still checked by `scripts/check.sh --check` (or `contexto_check`), which only reads — fixing a broken pointer is the parent's edit.
