// Pure helpers that give each agent session its own TMPDIR. No I/O. See index.js for the plugin.
import { basename } from "node:path"

export const AGENT_DIR = "opencode-agents"

const safe = (name) => String(name).replace(/[^A-Za-z0-9._-]/g, "_")

// <base>opencode-agents/<id>/ . The trailing "/" stays: scripts write both $TMPDIR/x and ${TMPDIR}x.
export function agentTmpdir(base, id) {
  const root = base.endsWith("/") ? base : `${base}/`
  return `${root}${AGENT_DIR}/${safe(id)}/`
}

// The shell hook has no session id. The tool hook has one, and sees the same command text first.
// Remember the session by command text; the shell hook takes the oldest entry for that command.
export function pendingCommands(ttlMs = 60_000, now = Date.now) {
  const queues = new Map()
  const fresh = (queue) => {
    const limit = now() - ttlMs
    while (queue.length && queue[0].at < limit) queue.shift()
    return queue
  }
  return {
    remember(command, sessionID) {
      if (typeof command !== "string" || !sessionID) return
      // Sweep every command, so an entry that is never taken does not stay for ever.
      for (const [key, old] of queues) if (!fresh(old).length) queues.delete(key)
      const queue = fresh(queues.get(command) ?? [])
      queue.push({ sessionID, at: now() })
      queues.set(command, queue)
    },
    take(command) {
      const queue = fresh(queues.get(command) ?? [])
      const entry = queue.shift()
      if (queue.length) queues.set(command, queue)
      else queues.delete(command)
      return entry?.sessionID
    },
    size: () => queues.size,
  }
}

// The TMPDIR for one shell command: the session folder, or a folder per directory when the session is unknown.
export function shellTmpdir(base, sessionID, cwd) {
  return agentTmpdir(base, sessionID ?? `cwd-${basename(cwd ?? "") || "root"}`)
}
