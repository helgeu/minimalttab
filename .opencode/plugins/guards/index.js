import { execFile } from "node:child_process"
import { mkdirSync, realpathSync } from "node:fs"
import { promisify } from "node:util"
import { check, sessionStartText } from "./rules.js"
import { pendingCommands, shellTmpdir } from "./tmpdir.js"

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

export default {
  id: "minimalttab.guards",
  async setup(ctx) {
    const cwd = ctx.location.directory
    const roots = [canonical(cwd), canonical(ctx.location.project?.canonical ?? cwd)]
    if (process.env.TMPDIR) roots.push(canonical(process.env.TMPDIR))

    const main = canonical(ctx.location.project?.canonical ?? cwd)
    const tmp = process.env.TMPDIR ? canonical(process.env.TMPDIR) : ""
    const base = process.env.TMPDIR
    const pending = pendingCommands()
    const isSubagent = new Map()
    // Implementer and reviewer agents run as subagent sessions. The owner and orchestrator run top-level.
    const subagent = async (event) => {
      const sessionID = event.sessionID ?? event.session?.id ?? event.context?.sessionID
      if (!sessionID) return false
      if (!isSubagent.has(sessionID)) {
        try {
          const session = await ctx.session.get({ sessionID })
          isSubagent.set(sessionID, Boolean(session?.parentID))
        } catch (error) {
          console.warn(`minimalttab.guards: session lookup failed, main checkout guard is off for ${sessionID}: ${error?.message ?? error}`)
          isSubagent.set(sessionID, false)
        }
      }
      return isSubagent.get(sessionID)
    }

    await ctx.tool.hook("execute.before", async (event) => {
      const guard = (await subagent(event)) ? { main, tmp, cwd } : null
      const message = check(event.tool, event.input, roots, guard)
      if (message) throw new Error(message)
      if (event.tool === "shell") pending.remember(event.input?.command, event.sessionID)
    })

    // Each agent shell gets its own TMPDIR under the system temp folder (a retro found agents sharing it).
    await ctx.shell.hook("create.before", (event) => {
      if (!base) return
      try {
        const dir = shellTmpdir(base, pending.take(event.command), event.cwd)
        mkdirSync(dir, { recursive: true, mode: 0o700 })
        event.env.TMPDIR = dir
      } catch (error) {
        console.warn(`minimalttab.guards: per-agent TMPDIR failed, the shell keeps the shared TMPDIR: ${error?.message ?? error}`)
      }
    })

    const seen = new Set()
    await ctx.session.hook("prompt", async (event) => {
      const sessionID = event?.sessionID
      if (!sessionID || seen.has(sessionID)) return
      seen.add(sessionID)
      try {
        await attempt("git", ["fetch", "-q", "origin"], cwd)
        const behind = Number(await attempt("git", ["rev-list", "--count", "main..origin/main"], cwd)) || 0
        const ready = (await attempt("bd", ["ready"], cwd)).split("\n").filter(Boolean).slice(0, 4)
        const value = sessionStartText({ behind, ready })
        if (value) await ctx.session.instructions.entry.put({ sessionID, key: "session-start", value })
      } catch {
        // fail silently: the session start note is optional
      }
    })
  },
}
