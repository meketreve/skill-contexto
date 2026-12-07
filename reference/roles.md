# Roles

`role` is the lane's job, not the agent file it runs. It has two uses: it picks a fixed
portrait in the sidebar/Hive panel, and `crosstalk_send { role: "..." }` addresses every peer
that declared it. One stable role per lane beats four synonyms for the same thing.

## Default vocabulary (10)

All ten exist in the plugin pool.

| Role | Use for |
|---|---|
| `coordinator` | the head of the project |
| `coder` | implementation lane |
| `reviewer` | review, diff reading |
| `tester` | tests, fixtures, verification |
| `architect` | hard diagnosis, design decisions |
| `migrator` | mechanical refactor or migration |
| `researcher` | reading, exploration, external research |
| `writer` | docs, prose, changelog |
| `operator` | shell, infra, automation |
| `debugger` | focused bug hunting |

## Choosing

- `role` ≠ agent: the `coordinator` agent can run a `coder` lane.
- `goal` carries the area; the role is the kind of work: `role: "designer", goal: "HUD"`.
- Map areas to the closest seed. Examples: audio → `builder`; map geometry → `architect`;
  HUD → `designer`; progression → `planner`; 3D modeling → `tinkerer`.
- The ten are the daily default, not a fence. If the lane is really `librarian`, declare
  `librarian`; the full pool is below.

## Full pool (46)

`analyst`, `architect`, `auditor`, `builder`, `coder`, `compiler`, `coordinator`, `debugger`,
`deployer`, `designer`, `editor`, `explorer`, `fixer`, `formatter`, `gardener`, `guardian`,
`hacker`, `integrator`, `librarian`, `linter`, `maintainer`, `manager`, `mentor`, `migrator`,
`operator`, `optimizer`, `parser`, `patcher`, `pioneer`, `planner`, `profiler`, `refactorer`,
`researcher`, `reviewer`, `scout`, `sentinel`, `shepherd`, `shipper`, `simplifier`, `steward`,
`strategist`, `tester`, `tinkerer`, `tracker`, `wrangler`, `writer`.

Each seed has two portraits (one per gender pool). Any other string is accepted, but the
portrait is random and `send { role }` cannot reach it.
