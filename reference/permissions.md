# Permissions — keeping the agent from deleting

The skill's scripts never write to the project: `check.sh` only validates, `index.sh` and
`hook.sh` only read. The only writes are temp files under `$TMPDIR`/`$SCRATCH` (cleaned by a
`trap`). That removes the **script** as a delete vector — the `tests/smoke.sh` `scripts_no_destructive`
group fails CI if a production script ever grows a recursive `rm`, `rmdir`, `git rm`, `mv`, `cp`
or `sed -i`.

It does not remove the harness's own tools. If the agent has free `shell`/`edit`, one bad command
can still delete `.claude/context/` or the repo. The remaining guard is a harness **deny** rule
plus git. The skill cannot set this for you: it is per-project (and per-user) configuration.

## opencode (V2)

`opencode.jsonc` — `permissions` is an ordered array, the last match wins, and `deny` is
hard-enforced (the operation is blocked, not prompted):

```jsonc
{
  "$schema": "https://opencode.ai/config.json",
  "permissions": [
    { "action": "shell", "resource": "rm -rf *", "effect": "deny" },
    { "action": "shell", "resource": "rm -r *",  "effect": "deny" },
    { "action": "shell", "resource": "rmdir *",  "effect": "deny" },
    { "action": "shell", "resource": "git clean *", "effect": "ask" },
    { "action": "shell", "resource": "git reset --hard *", "effect": "ask" }
  ]
}
```

`rm -f` on a temp file stays allowed (the skill's own scripts use it under `$TMPDIR`); only the
recursive forms are denied. A blunter alternative is a single `rm *` deny, at the cost of
blocking temp cleanup too. `shell` runs with the host user's authority, so prefer the narrow
allowlist; the scanner cannot see through `eval` and fails closed when a deny rule could apply.

## Claude Code

`.claude/settings.json` (project) or `~/.claude/settings.json` (user) takes a `permissions.deny`
list; `deny` beats `allow` and cannot be overridden by a lower scope:

```json
{
  "permissions": {
    "deny": ["Bash(rm -rf:*)", "Bash(rm -r:*)", "Bash(rmdir:*)", "Bash(git clean:*)", "Bash(git reset --hard:*)"]
  }
}
```

Caveat from the Claude Code docs: a `Bash(...)` rule matches the text the model typed, not the
program — it does not stop `/bin/rm -rf`, `bash -c 'rm -rf ...'`, or `rm -rf` run from inside an
allowed script. Treat it as a guardrail against the usual accident, not a sandbox. For a hard
boundary, use the harness sandbox or a `PreToolUse` hook that inspects the whole command.

## What this does not cover

`edit`/`write`/`patch` cannot be path-denied for `.claude/context/` without also blocking the
agent's legitimate writes there — the model owns those files by design (§9). So a deleted line
still needs git: the contract is "never delete `[✓]`/`[✗]`", and `git diff` / `git checkout --
.claude/context` is the recovery path. `check.sh` reports a missing required file; it never
restores one.
