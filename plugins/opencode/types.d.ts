/** Minimal ambient types for `@opencode/plugin`, which OpenCode injects at runtime —
 * nothing is installed; this exists so `tsc --noEmit` passes. Shape follows the
 * API surface index.ts uses (Plugin.define, ctx.tool, ctx.session). Keep in sync
 * with the upstream types when real ones become installable. */
declare module "@opencode/plugin" {
  export type SystemBlock = { type: "text"; text: string }

  export type ToolEvent = {
    sessionID: string
    input?: Record<string, unknown>
  }

  export type ContextEvent = {
    sessionID: string
    system: SystemBlock[]
    metadata?: Record<string, unknown>
    messages: Array<{ role: string; content: unknown }>
  }

  export type CompactionEvent = {
    sessionID: string
    system: SystemBlock[]
  }

  export type ToolEditor = {
    namespace(def: { name: string; description: string }): void
    add(def: {
      name: string
      description: string
      input: {
        type: "object"
        properties: Record<string, unknown>
        required?: string[]
        additionalProperties: boolean
      }
      options?: { namespace?: string; codemode?: boolean }
      execute(input: unknown): Promise<{ content: string }>
    }): void
  }

  export type SetupContext = {
    location: { directory: string }
    tool: {
      transform(cb: (editor: ToolEditor) => void | Promise<void>): Promise<void>
      hook(event: "execute.before" | "execute.after", cb: (event: ToolEvent) => void | Promise<void>): Promise<void>
    }
    session: {
      hook(event: "context", cb: (event: ContextEvent) => void | Promise<void>): Promise<void>
      hook(event: "compaction", cb: (event: CompactionEvent) => void | Promise<void>): Promise<void>
    }
  }

  export const Plugin: {
    define(def: { id: string; setup(ctx: SetupContext): void | Promise<void> }): unknown
  }
}
