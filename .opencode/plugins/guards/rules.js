// Pure matching logic for the command blocklist. No I/O. See index.js for the plugin.
import { homedir } from "node:os"
import { resolve } from "node:path"

export const MSG = {
  kill: "Stop a process by its recorded PID. Use scripts/stop.sh.",
  search: "Search the repo, .worktrees/ or $TMPDIR only.",
  tmp: "Use $TMPDIR for scratch files.",
  worktree: "Use scripts/worktree.sh <name>.",
  merge: "Use scripts/merge.sh <PR>.",
  tapMerge: "Tap merge needs -R helgeu/homebrew-tap and --match-head-commit <sha>.",
  pr: "Open a PR with scripts/pr.sh create --title <t> --body-file <f>, and change its body with scripts/pr.sh edit <pr> --body-file <f>. The body needs a \"## Acceptance\" section with \"- [x]\" items.",
  identity:
    "This command can print signing identity data (name, team ID, certificate hash). Pipe it into scripts/redact.sh, or into scripts/scan-log.sh - for a log, right after the command. Add 2>&1 first for codesign -d and release.sh, which print to stderr. Example: codesign -dvv <app> 2>&1 | scripts/redact.sh",
  tapOperand: "Tap merge takes one PR number or branch name, not a URL.",
  push: "Push your own branch. Main changes only through a merged PR.",
  load: "Run load only through scripts/load.sh <workers> <seconds>, after the owner says OK.",
  background:
    "Run each command in the foreground. Use the script that does the job (scripts/run.sh, scripts/e2e.sh, or scripts/load.sh for load).",
  verify: "Fix the cause of the hook failure. Run scripts/check.sh.",
  unknownCwd:
    "Cannot tell which directory this cd uses. Use an absolute path, or set the tool workdir instead of cd.",
  mainEdit: (main) =>
    `Do not edit the main checkout. Edit in your worktree under ${main}/.worktrees/<name> (create it with scripts/worktree.sh create <type>/<id>-<name>) or in $TMPDIR.`,
}

const SEARCH_TOOLS = new Set(["find", "rg", "grep", "fd", "du"])
const LOAD_TOOLS = new Set(["yes", "stress", "stress-ng"])
const WRAPPERS = new Set(["do", "then", "else", "elif", "sudo", "env", "xargs", "command", "exec", "nohup", "time", "timeout", "nice", "watch", "{", "!"])
const WRAPPER_VALUE_FLAGS = new Set(["-n", "-s", "-k", "--adjustment", "--interval", "--signal", "--kill-after"])
const SHELLS = new Set(["sh", "bash", "zsh", "dash", "ksh"])
const WRITE_TOOLS = new Set(["edit", "write", "patch"])
// The REST endpoints that change a PR body or create a PR: pulls, pulls/N, issues/N (a PR is an issue).
const PULLS_ENDPOINT = /^(?:repos\/([^/]+)\/([^/]+)\/)?(?:pulls(?:\/\d+)?|issues\/\d+)$/
const GRAPHQL_PR_WRITE = /\b(create|update)PullRequest\b/
// Short flags of `gh api` and `gh pr ...` that take a value: the rest of the cluster is that value.
const SHORT_VALUE_FLAGS = new Set(["R", "t", "b", "F", "B", "a", "l", "m", "p", "r", "X", "f", "H", "q"])
const MERGE_ENDPOINT = /^\/?(repos\/[^/]+\/[^/]+\/)?pulls\/\d+\/merge\/?$/
const TAP_REPO = "helgeu/homebrew-tap"
const TMP_RE = /^(\/private)?\/tmp(\/|$)/

function matchParen(command, from) {
  let depth = 1
  for (let k = from; k < command.length; k++) {
    if (command[k] === "(") depth++
    else if (command[k] === ")" && --depth === 0) return k
  }
  return -1
}

// Index of the last ")" when "$((" at `from` is arithmetic (the outer pair closes with "))"), else -1.
function arithmeticEnd(command, from) {
  if (!command.startsWith("$((", from)) return -1
  let depth = 2
  let prevDepth = 0
  for (let k = from + 3; k < command.length; k++) {
    const c = command[k]
    if (c === "(") depth++
    else if (c === ")") {
      const was = depth
      depth--
      if (depth === 0) return command[k - 1] === ")" && prevDepth === 2 ? k : -1
      prevDepth = was
    }
  }
  return -1
}

export function tokenize(command) {
  const segments = [[]]
  let word = ""
  let has = false
  let quote = ""
  const push = () => {
    if (has) segments.at(-1).push({ word })
    word = ""
    has = false
  }
  const split = () => {
    push()
    if (segments.at(-1).length) segments.push([])
  }
  const heredocs = []
  const skipBodies = (from) => {
    let i = from
    for (const delim of heredocs) {
      while (i < command.length) {
        let end = command.indexOf("\n", i)
        if (end < 0) end = command.length
        const line = command.slice(i, end)
        i = Math.min(end + 1, command.length)
        if (line.trim() === delim.name || (!delim.dash && line === delim.name)) break
      }
    }
    heredocs.length = 0
    return i
  }
  const readHeredoc = (from) => {
    let j = from
    const dash = command[j] === "-"
    if (dash) j++
    while (command[j] === " " || command[j] === "\t") j++
    if (!/[A-Za-z_'"]/.test(command[j] ?? "")) return from - 1
    let name = ""
    let q = ""
    while (j < command.length) {
      const ch = command[j]
      if (q) {
        if (ch === q) q = ""
        else name += ch
      } else if (ch === "'" || ch === '"') q = ch
      else if (/[\s;|&<>()]/.test(ch)) break
      else name += ch
      j++
    }
    if (name) heredocs.push({ name, dash })
    return j - 1
  }
  for (let i = 0; i < command.length; i++) {
    const c = command[i]
    if (quote) {
      if (c === quote) quote = ""
      else if (c === "\\" && quote === '"' && i + 1 < command.length) word += command[++i]
      else word += c
      continue
    }
    const arithEnd = c === "$" ? arithmeticEnd(command, i) : -1
    if (arithEnd > 0) {
      word += "$(("
      has = true
      let k = i + 3
      while (k < arithEnd - 1) {
        const ch = command[k]
        let close = -1
        if (ch === "$" && command[k + 1] === "(") close = matchParen(command, k + 2)
        else if (ch === "`") close = command.indexOf("`", k + 1)
        if (close < 0) {
          if (ch === " " || ch === "\t") push()
          else word += ch
          has = true
          k++
          continue
        }
        const from = ch === "`" ? k + 1 : k + 2
        split()
        segments.splice(-1, 0, ...tokenize(command.slice(from, close)))
        k = close + 1
      }
      word += "))"
      i = arithEnd
    } else if (c === "'" || c === '"') {
      quote = c
      has = true
    } else if (c === "\\" && i + 1 < command.length) {
      word += command[++i]
      has = true
    } else if (c === "<" && command[i + 1] === "<" && command[i + 2] !== "<" && command[i - 1] !== "<") {
      push()
      i = readHeredoc(i + 2)
    } else if (c === " " || c === "\t") push()
    else if (c === "`") {
      push()
      segments.at(-1).push({ word: c })
      split()
    } else if (c === "(" || c === ")") split()
    else if (c === "\n" && heredocs.length) {
      split()
      i = skipBodies(i + 1) - 1
    } else if (c === ";" || c === "\n" || c === "|" || c === "&") {
      if (c === "&" && command[i - 1] === ">") continue
      if (c === "|" && command[i - 1] === ">") continue
      const single = c === "&" && command[i + 1] !== "&" && command[i - 1] !== "&" && command[i + 1] !== ">"
      const pipe = c === "|" && command[i + 1] !== "|"
      while (command[i + 1] === c && c !== ";" && c !== "\n") i++
      if (pipe) {
        push()
        if (segments.at(-1).length) segments.at(-1).pipe = true
      }
      if (single) {
        push()
        if (segments.at(-1).length) segments.at(-1).background = true
      }
      split()
    } else if (c === ">") {
      push()
      let op = ">"
      while (command[i + 1] === ">") i++
      if (command[i + 1] === "&") {
        op = ">&"
        i++
      } else if (command[i + 1] === "|") i++
      segments.at(-1).push({ word: op, redirect: true })
    } else {
      word += c
      has = true
    }
  }
  push()
  return segments.filter((s) => s.length)
}

function argv(segment) {
  const words = segment.map((t) => (t.redirect ? { redirect: t.word } : t.word))
  let i = 0
  while (i < words.length && typeof words[i] === "string") {
    const w = words[i]
    if (/^[A-Za-z_][A-Za-z0-9_]*=/.test(w)) i++
    else if (WRAPPERS.has(w)) {
      i++
      if (["timeout", "nice", "watch"].includes(w)) {
        while (typeof words[i] === "string" && words[i].startsWith("-")) i += WRAPPER_VALUE_FLAGS.has(words[i]) ? 2 : 1
        if (w === "timeout") i++
      }
    } else break
  }
  return words.slice(i)
}

const base = (p) => p.split("/").at(-1)

function underAny(path, roots) {
  return roots.some((r) => r && (path === r || path.startsWith(r.endsWith("/") ? r : r + "/")))
}

function checkSearch(name, args, roots) {
  let positional = []
  let explicitPattern = false
  for (let i = 0; i < args.length; i++) {
    const a = args[i]
    if (typeof a !== "string") continue
    if (name === "find") {
      if (a.startsWith("-") || a === "!" || a === "(") break
      positional.push(a)
      continue
    }
    if (["-e", "-f", "--regexp", "--file"].includes(a)) explicitPattern = true
    if (["-g", "--glob", "-e", "-t", "-T", "--type", "-f", "-m", "--regexp", "--file"].includes(a)) {
      i++
      continue
    }
    if (!a.startsWith("-")) positional.push(a)
  }
  if ((name === "rg" || name === "grep" || name === "fd") && !explicitPattern) positional = positional.slice(1)
  return positional.some((p) => p.startsWith("/") && !underAny(p, roots)) ? MSG.search : null
}

function gitParts(args) {
  let i = 1
  while (i < args.length && typeof args[i] === "string" && args[i].startsWith("-")) {
    i += ["-C", "-c", "--git-dir", "--work-tree", "--namespace"].includes(args[i]) ? 2 : 1
  }
  return { sub: args[i], rest: args.slice(i + 1).filter((a) => typeof a === "string") }
}

const COMMIT_VALUE_FLAGS = new Set(["m", "F", "C", "c", "t", "S", "u", "e"])

function hasShort(rest, letter, valueFlags) {
  for (const a of rest) {
    if (a === "--") break
    if (!/^-[A-Za-z]+$/.test(a)) continue
    for (const ch of a.slice(1)) {
      if (ch === letter) return true
      if (valueFlags.has(ch)) break
    }
  }
  return false
}

function isMainRef(ref) {
  const dst = ref.includes(":") ? ref.split(":").at(-1) : ref
  const name = dst.replace(/^\+/, "").replace(/^refs\/heads\//, "")
  return name === "main"
}

function checkGit(args) {
  const { sub, rest } = gitParts(args)
  if (rest.includes("--no-verify")) return MSG.verify
  if (sub === "worktree" && rest[0] === "add") return MSG.worktree
  if (sub === "commit" && hasShort(rest, "n", COMMIT_VALUE_FLAGS)) return MSG.verify
  if (sub === "push") {
    if (rest.some((a) => a === "--force" || a.startsWith("--force-with-lease") || a === "--force-if-includes"))
      return MSG.push
    if (hasShort(rest, "f", new Set(["o"]))) return MSG.push
    const refs = rest.filter((a) => !a.startsWith("-"))
    if (refs.slice(1).some(isMainRef)) return MSG.push
  }
  return null
}

// Repo names given by -R/--repo words in `gh pr ...` arguments. "?" marks a short-flag cluster with R that the guard cannot read.
function repoFlags(words) {
  const repos = []
  for (let i = 0; i < words.length; i++) {
    const a = words[i]
    if (a === "--") break
    if (a === "-R" || a === "--repo") repos.push(words[++i] ?? "")
    else if (a.startsWith("--repo=")) repos.push(a.slice(7))
    else if (a.startsWith("-R")) repos.push(a.slice(2).replace(/^=/, ""))
    else if (/^-[A-Za-z]+$/.test(a) && a.includes("R")) repos.push("?")
  }
  return repos
}

function hasMatchHead(words) {
  for (let i = 0; i < words.length; i++) {
    const a = words[i]
    if (a === "--match-head-commit") return Boolean(words[i + 1]) && !words[i + 1].startsWith("-")
    if (a.startsWith("--match-head-commit=")) return a.length > "--match-head-commit=".length
  }
  return false
}

const GH_VALUE_FLAGS = new Set(["-R", "--repo", "--match-head-commit", "-b", "--body", "-F", "--body-file", "-t", "--subject", "-A", "--author-email"])

// The words that are not flags, or values of flags, in gh arguments. Flags can stand before `pr`, between `pr` and `merge`, and after it.
function positionals(words) {
  const out = []
  for (let i = 0; i < words.length; i++) {
    const a = words[i]
    if (a === "--") {
      out.push(...words.slice(i + 1))
      break
    }
    if (GH_VALUE_FLAGS.has(a)) i++
    else if (/^-[A-Za-z]{2,}$/.test(a) && GH_VALUE_FLAGS.has("-" + a.at(-1))) i++
    else if (!a.startsWith("-")) out.push(a)
  }
  return out
}

// The operand of `gh pr merge` may be a number, a branch name, or missing. A URL makes gh ignore -R.
const MERGE_OPERAND = /^[A-Za-z0-9._/-]+$/
const badOperand = (operands) =>
  operands.length > 1 || operands.some((o) => !MERGE_OPERAND.test(o) || o.includes("github.com"))

// The short flags in a cluster such as -bTEXT or -dFfile, up to the first value flag, whose value is the rest.
function shortFlags(word) {
  if (!/^-[A-Za-z]/.test(word)) return []
  const out = []
  for (const ch of word.slice(1)) {
    out.push(ch)
    if (SHORT_VALUE_FLAGS.has(ch)) break
  }
  return out
}

// `gh pr edit` flags that set the body: --body, --body-file (also with =), -b and -F (also with an attached value).
function hasBodyFlag(words) {
  for (const a of words) {
    if (a === "--") break
    if (/^--body(-file)?(=|$)/.test(a)) return true
    if (!a.startsWith("--") && shortFlags(a).some((f) => f === "b" || f === "F")) return true
  }
  return false
}

// A `gh api` endpoint word as { repo } when it is a PR write target, else null. repo is "owner/name" or "" when the endpoint has none.
function pullsTarget(word) {
  const path = word.replace(/^https:\/\/api\.github\.com/, "").replace(/\?.*$/, "").replace(/^\/+/, "").replace(/\/+$/, "")
  const m = PULLS_ENDPOINT.exec(path)
  return m ? { repo: m[1] ? `${m[1]}/${m[2]}` : "" } : null
}

// Whether `gh api` words make a call that is not a plain GET: a method other than GET (-X PATCH, -XPATCH,
// --method PATCH, --method=patch) or, with no method, any field or input flag (-f, -F, --field, --raw-field, --input; attached or with =).
function apiWrites(words) {
  let method = ""
  let hasBody = false
  for (let i = 0; i < words.length; i++) {
    const a = words[i]
    if (a === "--") break
    if (a === "--method") method = words[++i] ?? ""
    else if (a.startsWith("--method=")) method = a.slice(9)
    else if (/^--(field|raw-field|input)(=|$)/.test(a)) hasBody = true
    else if (!a.startsWith("--")) {
      const flags = shortFlags(a)
      const last = flags.at(-1)
      if (flags.includes("f") || flags.includes("F")) hasBody = true
      if (last === "X") method = a.length > 1 + flags.length ? a.slice(1 + flags.length) : (words[++i] ?? "")
    }
  }
  if (method) return method.toUpperCase() !== "GET"
  return hasBody
}

function checkGh(args) {
  const rest = args.slice(1).filter((a) => typeof a === "string")
  const pos = positionals(rest)
  const tapOnly = () => {
    const repos = repoFlags(rest)
    return repos.length > 0 && repos.every((r) => r === TAP_REPO)
  }
  if (pos[0] === "pr" && pos[1] === "create" && !tapOnly()) return MSG.pr
  if (pos[0] === "pr" && pos[1] === "edit" && hasBodyFlag(rest) && !tapOnly()) return MSG.pr
  if (pos[0] === "api") {
    const targets = pos.slice(1).map(pullsTarget).filter(Boolean)
    if (targets.some((t) => t.repo !== TAP_REPO) && apiWrites(rest)) return MSG.pr
    if (rest.some((a) => GRAPHQL_PR_WRITE.test(a))) return MSG.pr
  }
  if (pos[0] === "pr" && pos[1] === "merge") {
    const repos = repoFlags(rest)
    if (repos.length === 0 || repos.some((r) => r !== TAP_REPO)) return MSG.merge
    if (badOperand(pos.slice(2))) return MSG.tapOperand
    return hasMatchHead(rest) ? null : MSG.tapMerge
  }
  if (pos[0] === "api" && rest.some((a) => MERGE_ENDPOINT.test(a))) return MSG.merge
  return null
}

const REDACTOR_RELATIVE = /^(\.\/)?scripts\/(redact|scan-log)\.sh$/
const escapeRegExp = (t) => t.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")

// The repo's own scripts/redact.sh or scripts/scan-log.sh: relative (the cwd is the repo), or an absolute
// path in a repo root (the session directory or the main checkout) or in a worktree of the main checkout.
function isRedactor(path, repoRoots) {
  if (REDACTOR_RELATIVE.test(path)) return true
  return repoRoots.some(
    (root) => root && new RegExp(`^${escapeRegExp(root.replace(/\/$/, ""))}(/\\.worktrees/[^/]+)?/scripts/(redact|scan-log)\\.sh$`).test(path),
  )
}
const LOGS_ENDPOINT = /\/actions\/(runs|jobs)\/\d+\/logs\/?$/

// Whether a command can print signing identity data. Returns { stderr } (true when the data goes to stderr) or null.
function identityPrinter(name, args) {
  // `bash scripts/release.sh ...` runs the script: look at the script, not at the shell.
  if (SHELLS.has(name)) {
    const i = args.findIndex((a, k) => k > 0 && typeof a === "string" && !a.startsWith("-"))
    if (i > 0) return identityPrinter(base(args[i]), args.slice(i))
    return null
  }
  const words = args.filter((a) => typeof a === "string").slice(1)
  if (name === "codesign" && words.some((w) => w === "--display" || w.startsWith("--display=") || /^-[A-Za-z]*d[A-Za-z]*$/.test(w)))
    return { stderr: true }
  if (name === "security" && positionals(words)[0] === "find-identity") return { stderr: false }
  if (name === "release.sh" && words.includes("--dry-run")) return { stderr: true }
  if (name === "gh") {
    const pos = positionals(words)
    if (pos[0] === "run" && pos[1] === "view" && words.some((w) => w === "--log" || w === "--log-failed")) return { stderr: false }
    if (pos[0] === "api" && words.some((w) => LOGS_ENDPOINT.test(w))) return { stderr: false }
  }
  return null
}

function mergesStderr(args) {
  return args.some((a, i) => typeof a === "object" && a.redirect === ">&" && args[i + 1] === "1")
}

// The output must go straight into scripts/redact.sh or scripts/scan-log.sh.
function redactedPipe(segments, index, printer, args, repoRoots) {
  if (printer.stderr && !mergesStderr(args)) return false
  const segment = segments[index]
  const next = segments[index + 1]
  if (!segment.pipe || !next) return false
  const first = argv(next)[0]
  return typeof first === "string" && isRedactor(first, repoRoots)
}

function checkTmpWrite(args) {
  const redirects = []
  for (let i = 0; i < args.length; i++) {
    const a = args[i]
    if (typeof a === "object" && a.redirect !== ">&" && typeof args[i + 1] === "string") redirects.push(args[i + 1])
  }
  if (redirects.some((p) => TMP_RE.test(p))) return MSG.tmp
  const name = typeof args[0] === "string" ? base(args[0]) : ""
  const words = args.filter((a) => typeof a === "string").slice(1)
  const operands = words.filter((a) => !a.startsWith("-"))
  if (name === "tee" && operands.some((p) => TMP_RE.test(p))) return MSG.tmp
  if (["cp", "mv", "install", "ln"].includes(name) && operands.length > 1 && TMP_RE.test(operands.at(-1))) return MSG.tmp
  if (["touch", "mkdir"].includes(name) && operands.some((p) => TMP_RE.test(p))) return MSG.tmp
  return null
}

const unprivate = (p) => p.replace(/^\/private(?=\/)/, "")

function underDir(path, dir) {
  const a = unprivate(path)
  const d = unprivate(dir)
  return a === d || a.startsWith(d.endsWith("/") ? d : d + "/")
}

// guard = { main, tmp, cwd }: the main checkout, $TMPDIR and the session directory.
export function mainEditTarget(path, guard) {
  if (typeof path !== "string" || !path || path.includes("$(") || path.includes("`")) return null
  const tmpVar = /^\$\{?TMPDIR\}?(\/|$)/.test(path)
  if (tmpVar) return null
  if (path.startsWith("$") || path.startsWith("~")) return null
  if (!guard.cwd && !path.startsWith("/")) return null
  const full = resolve(guard.cwd ?? "/", path)
  if (!underDir(full, guard.main)) return null
  if (underDir(full, resolve(guard.main, ".worktrees"))) return null
  if (guard.tmp && underDir(full, guard.tmp)) return null
  return full
}

function writeTargets(args) {
  const out = []
  for (let i = 0; i < args.length; i++) {
    const a = args[i]
    if (typeof a === "object" && a.redirect !== ">&" && typeof args[i + 1] === "string") out.push(args[i + 1])
  }
  const name = typeof args[0] === "string" ? base(args[0]) : ""
  const words = args.filter((a) => typeof a === "string").slice(1)
  const operands = words.filter((a) => a && !a.startsWith("-"))
  if (name === "tee" || name === "rm" || name === "mv") out.push(...operands)
  if (name === "cp" && operands.length > 1) out.push(operands.at(-1))
  if (name === "sed" && words.some((a) => /^-[A-Za-z]*i/.test(a) || a.startsWith("--in-place"))) out.push(...operands.slice(1))
  return out
}

const isRelative = (p) => p && !/^[/$~]/.test(p)

function checkMainWrite(args, guard) {
  if (!guard.cwd && writeTargets(args).some(isRelative)) return MSG.unknownCwd
  const hit = writeTargets(args).some((p) => mainEditTarget(p, guard))
  return hit ? MSG.mainEdit(guard.main) : null
}

// The directory after `cd <arg>`, or null when the guard cannot resolve it ($(...), backticks, -, other $VAR).
function cdTarget(dir, arg, guard) {
  const home = guard.home ?? homedir()
  if (arg === undefined) return home
  if (typeof arg !== "string" || arg === "-" || arg.startsWith("-")) return null
  let expanded = arg.replace(/^~(?=\/|$)/, home).replace(/^\$\{?HOME\}?(?=\/|$)/, home)
  if (guard.tmp) expanded = expanded.replace(/^\$\{?TMPDIR\}?(?=\/|$)/, guard.tmp)
  if (/[$~`]/.test(expanded)) return null
  if (expanded.startsWith("/")) return resolve(expanded)
  return dir ? resolve(dir, expanded) : null
}

const ENDLESS = ["true", ":", "false", "1"]

function isEndlessCondition(args) {
  if (ENDLESS.includes(args[1])) return true
  return (args[1] === "[" || args[1] === "[[") && ENDLESS.includes(args[2]) && ["]", "]]"].includes(args[3])
}

function shellScript(args) {
  const i = args.findIndex((a) => typeof a === "string" && /^-[A-Za-z]*c[A-Za-z]*$/.test(a))
  return i > 0 && typeof args[i + 1] === "string" ? args[i + 1] : ""
}

export function checkShell(command, roots = [], guard = null) {
  let dir = guard?.cwd
  const segments = tokenize(command)
  for (const [index, segment] of segments.entries()) {
    const args = argv(segment)
    if (!args.length) continue
    const name = typeof args[0] === "string" ? base(args[0]) : ""
    const scoped = guard && { ...guard, cwd: dir }
    if (scoped && name === "cd") dir = cdTarget(dir, args[1], guard)
    if (segment.background) return MSG.background
    if (LOAD_TOOLS.has(name)) return MSG.load
    if ((name === "while" || name === "until") && isEndlessCondition(args)) return MSG.load
    if (SHELLS.has(name) || name === "eval") {
      const script = name === "eval" ? args.slice(1).filter((a) => typeof a === "string").join(" ") : shellScript(args)
      const r = script ? checkShell(script, roots, scoped) : null
      if (r) return r
    }
    if (name === "pkill" || name === "killall") return MSG.kill
    if (name === "git") {
      const r = checkGit(args)
      if (r) return r
    }
    if (name === "gh") {
      const r = checkGh(args)
      if (r) return r
    }
    const printer = identityPrinter(name, args)
    if (printer && !redactedPipe(segments, index, printer, args, [roots[0], guard?.main])) return MSG.identity
    if (SEARCH_TOOLS.has(name)) {
      const r = checkSearch(name, args.slice(1), roots)
      if (r) return r
    }
    const t = checkTmpWrite(args)
    if (t) return t
    const m = scoped && checkMainWrite(args, scoped)
    if (m) return m
  }
  return null
}

export function checkWrite(input, guard = null) {
  for (const [key, value] of Object.entries(input ?? {})) {
    if (/path|file/i.test(key) && typeof value === "string" && TMP_RE.test(value)) return MSG.tmp
    if (guard && /path|file/i.test(key) && mainEditTarget(value, guard)) return MSG.mainEdit(guard.main)
  }
  return null
}

export function check(tool, input, roots = [], guard = null) {
  if (tool === "shell" || tool === "bash") return checkShell(String(input?.command ?? ""), roots, guard)
  if (WRITE_TOOLS.has(tool)) return checkWrite(input, guard)
  return null
}

export function sessionStartText({ behind, ready }) {
  const lines = []
  if (behind > 0) lines.push(`Main checkout is ${behind} commits behind origin/main. Run git pull --ff-only.`)
  const items = (ready ?? []).slice(0, 4)
  if (items.length) lines.push("bd ready:", ...items)
  return lines.join("\n")
}
