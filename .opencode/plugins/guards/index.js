import { execFile } from "node:child_process"
import { realpathSync } from "node:fs"
import { promisify } from "node:util"
import { check, sessionStartText } from "./rules.js"

const run = promisify(execFile)

const attempt = async (cmd, args, cwd) => {
  try {
    const { stdout } = await run(cmd, args, { cwd, timeout: 8000 })
    return stdout.trim()
  } catch {
    return ""
  }
}

const canonical = (p) => {
  try {
    return realpathSync(p)
  } catch {
    return p
  }
}

const sessionIDOf = (event) => event?.sessionID ?? event?.data?.sessionID ?? event?.properties?.sessionID

export default {
  id: "minimalttab.guards",
  async setup(ctx) {
    const cwd = ctx.location.directory
    const roots = [canonical(cwd), canonical(ctx.location.project?.canonical ?? cwd)]
    if (process.env.TMPDIR) roots.push(canonical(process.env.TMPDIR))

    await ctx.tool.hook("execute.before", (event) => {
      const message = check(event.tool, event.input, roots)
      if (message) throw new Error(message)
    })

    const controller = new AbortController()
    void (async () => {
      try {
        for await (const event of ctx.event.subscribe({ types: ["session.created"], signal: controller.signal })) {
          if (event?.data?.parentID || event?.properties?.parentID) continue
          const sessionID = sessionIDOf(event)
          if (!sessionID) continue
          await attempt("git", ["fetch", "-q", "origin"], cwd)
          const behind = Number(await attempt("git", ["rev-list", "--count", "main..origin/main"], cwd)) || 0
          const ready = (await attempt("bd", ["ready"], cwd)).split("\n").filter(Boolean).slice(0, 5)
          const value = sessionStartText({ behind, ready })
          if (value) await ctx.session.instructions.entry.put({ sessionID, key: "session-start", value })
        }
      } catch {
        // fail silently: the session start note is optional
      }
    })()
    return () => controller.abort()
  },
}
