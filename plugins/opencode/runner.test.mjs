/** Regression test for NOTAS item 8: under the OpenCode runtime `process.execPath` is the
 * opencode binary (Bun), not node — the launcher must be handed to a real node instead.
 * Covers pickRunner: CONTEXTO_NODE > node-like execPath > node on PATH. Pure: the
 * filesystem is faked, so this runs anywhere node runs. */
import test from "node:test"
import assert from "node:assert/strict"
import { pickRunner } from "./runner.ts"

const existsNothing = () => false

test("(a) bun defined + execPath opencode.exe → node from PATH", () => {
  const node = pickRunner(
    { PATH: "/usr/bin:/usr/local/bin", platform: "linux" },
    { execPath: "/app/opencode.exe" },
    (p) => p === "/usr/bin/node",
  )
  assert.equal(node, "/usr/bin/node")
})

test("(a2) same on Windows, node.exe resolved by name", () => {
  const node = pickRunner(
    { PATH: 'C:\\Windows;C:\\tools', platform: "win32" },
    { execPath: "C:\\app\\opencode.exe" },
    (p) => p === "C:\\tools\\node.exe",
  )
  assert.equal(node, "C:\\tools\\node.exe")
})

test("(b) no bun: execPath itself is node → used directly", () => {
  const node = pickRunner(
    { PATH: "/usr/bin", platform: "linux" },
    { execPath: "/opt/node/bin/node" },
    existsNothing,
  )
  assert.equal(node, "/opt/node/bin/node")
})

test("(b2) plain node on PATH when execPath is not node-shaped", () => {
  const node = pickRunner(
    { PATH: "/usr/bin", platform: "linux" },
    { execPath: "/usr/bin/node" },
    existsNothing,
  )
  assert.equal(node, "/usr/bin/node")
})

test("(c) CONTEXTO_NODE overrides everything", () => {
  const node = pickRunner(
    { CONTEXTO_NODE: "/custom/node", PATH: "/usr/bin", platform: "linux" },
    { execPath: "/app/opencode.exe" },
    (p) => p === "/custom/node" || p === "/usr/bin/node",
  )
  assert.equal(node, "/custom/node")
})

test("(c2) CONTEXTO_NODE that does not exist is ignored", () => {
  const node = pickRunner(
    { CONTEXTO_NODE: "/gone/node", PATH: "/usr/bin", platform: "linux" },
    { execPath: "/app/opencode.exe" },
    (p) => p === "/usr/bin/node",
  )
  assert.equal(node, "/usr/bin/node")
})

test("no node anywhere → undefined (caller degrades)", () => {
  assert.equal(pickRunner({ PATH: "", platform: "linux" }, { execPath: "/app/opencode.exe" }, existsNothing), undefined)
})
