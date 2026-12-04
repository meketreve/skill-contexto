/** Runner resolution, isolated from index.ts so tests can import it without pulling
 * the `@opencode/plugin` host import (which only exists inside the OpenCode runtime).
 * A real node, never the host binary: inside the OpenCode runtime `process.execPath` is
 * the opencode executable (also when the host is Bun), and handing it the launcher makes
 * its CLI reject the script's flags. Order: CONTEXTO_NODE, then `process.execPath` only
 * when it is node, then `node` on PATH. Pure (no fs): `exists` is injected, so this is
 * testable without a filesystem — see runner.test.mjs.
 */
import { basename, join } from "node:path"

/** Path join that follows `platform` (the real OS join would break POSIX paths on
 * Windows), so the pure function is testable on any OS. */
function buildPath(platform: string, dir: string, name: string): string {
  if (platform !== "win32") return `${dir}/${name}`.replace(/\/{2,}/g, "/")
  return join(dir, name)
}

export function pickRunner(
  env: { CONTEXTO_NODE?: string; PATH?: string; platform?: string },
  proc: { execPath: string },
  exists: (path: string) => boolean = () => true,
): string | undefined {
  const override = env.CONTEXTO_NODE?.trim()
  if (override && exists(override)) return override
  const platform = env.platform ?? "linux"
  if (/^node(\.exe)?$/i.test(basename(proc.execPath))) return proc.execPath
  const dirs = (env.PATH ?? "")
    .split(platform === "win32" ? ";" : ":")
    .map((dir) => dir.replace(/^"|"$/g, "").trim())
    .filter(Boolean)
  const names = platform === "win32" ? ["node.exe", "node"] : ["node"]
  for (const dir of dirs) {
    for (const name of names) {
      const candidate = buildPath(platform, dir, name)
      if (exists(candidate)) return candidate
    }
  }
  return undefined
}
