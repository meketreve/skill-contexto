# contexto — OpenCode plugin

OpenCode V2 plugin doing for opencode what `scripts/hook.sh` does for Claude Code:
injects project memory (`.claude/context/`) into each request, on compaction and in
subagent starts, adds native read-only tools (`contexto_recall/brief/health/status/check/
checked`) and queues budget warnings. Reads the same bash scripts through
`scripts/win/ctx.mjs`; silent when `.claude/context/` is absent. It never writes:
promotion to `LEARNINGS.md`/`memory/`/`BUGS.md` is the agent's own edit.

## CI

```yaml
- run: npm ci && npm run typecheck && node --test
  working-directory: plugins/opencode
```

`npm ci` needs a lockfile — if none exists in CI, use
`npm install --no-save typescript @types/node && npm run typecheck && node --test`.
Node **22+** required: `node --test` runs `runner.test.mjs`, which imports the
TypeScript `runner.ts` directly (`--experimental-strip-types`, default-on from
node 22.6; on node 20 pass `node --experimental-strip-types --test`). Nothing
external is installed: `@opencode/plugin` is injected by the host at runtime
and typed in `types.d.ts`; the plugin code itself is typechecked, not executed,
in CI.
