import assert from "node:assert/strict"
import { existsSync, mkdtempSync, rmSync } from "node:fs"
import { tmpdir } from "node:os"
import { join } from "node:path"
import { test } from "node:test"
import plugin from "./index.js"
import { agentTmpdir, pendingCommands, shellTmpdir } from "./tmpdir.js"

const BASE = "/var/folders/ab/cd/T/"

test("agentTmpdir gives each session its own folder under the base, with a trailing slash", () => {
  const a = agentTmpdir(BASE, "ses_a")
  const b = agentTmpdir(BASE, "ses_b")
  assert.equal(a, "/var/folders/ab/cd/T/opencode-agents/ses_a/")
  assert.notEqual(a, b)
  assert.equal(agentTmpdir("/x/T", "s"), "/x/T/opencode-agents/s/")
})

test("agentTmpdir cannot leave the agent folder", () => {
  assert.equal(agentTmpdir(BASE, "../../etc"), "/var/folders/ab/cd/T/opencode-agents/.._.._etc/")
  assert.ok(!agentTmpdir(BASE, "a/b").includes("a/b"))
})

test("shellTmpdir falls back to a folder per directory when the session is unknown", () => {
  assert.equal(shellTmpdir(BASE, undefined, "/w/.worktrees/fix-x"), `${BASE}opencode-agents/cwd-fix-x/`)
  assert.equal(shellTmpdir(BASE, "ses_a", "/w"), `${BASE}opencode-agents/ses_a/`)
})

test("two sessions with the same command text get two entries, oldest first", () => {
  const p = pendingCommands()
  p.remember("git status", "ses_a")
  p.remember("git status", "ses_b")
  assert.equal(p.take("git status"), "ses_a")
  assert.equal(p.take("git status"), "ses_b")
  assert.equal(p.take("git status"), undefined)
})

test("an entry for a command that never ran expires", () => {
  let t = 0
  const p = pendingCommands(1000, () => t)
  p.remember("ls", "ses_a")
  t = 2000
  assert.equal(p.take("ls"), undefined)
})

test("remember drops expired entries of other commands", () => {
  let t = 0
  const p = pendingCommands(1000, () => t)
  for (let i = 0; i < 50; i++) p.remember(`never runs ${i}`, "ses_a")
  assert.equal(p.size(), 50)
  t = 2000
  p.remember("ls", "ses_b")
  assert.equal(p.size(), 1)
  assert.equal(p.take("ls"), "ses_b")
  assert.equal(p.size(), 0)
})

// Start two agent sessions at the same time through the real plugin, with a fake context.
async function startPlugin(base) {
  const hooks = {}
  const ctx = {
    location: { directory: "/w/.worktrees/x", project: { canonical: "/w" } },
    tool: { hook: async (name, fn) => (hooks[name] = fn) },
    shell: { hook: async (name, fn) => (hooks[`shell.${name}`] = fn) },
    session: { hook: async () => {}, get: async () => ({}) },
  }
  const saved = process.env.TMPDIR
  process.env.TMPDIR = base
  try {
    await plugin.setup(ctx)
  } finally {
    process.env.TMPDIR = saved
  }
  return hooks
}

test("two agents that start at the same time get different TMPDIR folders", async () => {
  const base = `${mkdtempSync(join(tmpdir(), "tmpdir-test-"))}/`
  try {
    const hooks = await startPlugin(base)
    const runCommand = async (sessionID, command) => {
      await hooks["execute.before"]({ tool: "shell", sessionID, input: { command } })
      const event = { command, cwd: "/w/.worktrees/x", env: {} }
      hooks["shell.create.before"](event)
      return event.env.TMPDIR
    }
    const [a, b] = await Promise.all([runCommand("ses_a", "echo $TMPDIR"), runCommand("ses_b", "echo $TMPDIR")])
    assert.notEqual(a, b)
    for (const dir of [a, b]) {
      assert.ok(dir.startsWith(base), `${dir} is under the system temp folder`)
      assert.ok(dir.endsWith("/"))
      assert.ok(existsSync(dir), `${dir} exists`)
    }
    assert.equal(await runCommand("ses_a", "pwd"), a, "one session keeps its folder")
  } finally {
    rmSync(base, { recursive: true, force: true })
  }
})

test("a shell command that the guard refuses does not take a folder", async () => {
  const base = `${mkdtempSync(join(tmpdir(), "tmpdir-test-"))}/`
  try {
    const hooks = await startPlugin(base)
    await assert.rejects(hooks["execute.before"]({ tool: "shell", sessionID: "ses_a", input: { command: "pkill MinimAltTab" } }))
    const event = { command: "pkill MinimAltTab", cwd: "/w/.worktrees/x", env: {} }
    hooks["shell.create.before"](event)
    assert.ok(event.env.TMPDIR.endsWith("/opencode-agents/cwd-x/"))
  } finally {
    rmSync(base, { recursive: true, force: true })
  }
})
