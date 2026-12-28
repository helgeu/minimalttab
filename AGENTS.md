# MinimAltTab — agent guide

A minimal macOS window switcher (Option+Tab) in Swift. Menu bar app, MIT, clean-room.

## Read first

| File | Use |
|---|---|
| `docs/PLAN.md` | Spec, decisions, step order. The resume point. |
| `docs/ARCHITECTURE.md` | Modules, functional core / imperative shell, code style |
| `docs/GOTCHAS.md` | Known traps. Add to it when you learn one. |
| `docs/ai/IMPLEMENT.md` | Workflow for implementer agents |
| `docs/ai/REVIEW.md` | Workflow and checklist for reviewer agents |
| `docs/ai/RETRO.md` | Workflow for retro agents |

## Hard rules

- **Clean-room.** Never open, search, or copy alt-tab-macos (GPL-3.0) or other
  GPL window switchers. Use Apple documentation only.
- **Separate review.** The agent that writes code never reviews it. A new
  reviewer session does.
- **One issue, one branch, one PR.** Branch from up-to-date `main`. Squash-merge.
- **Gate.** `scripts/check.sh` must pass before every commit and push. Never use
  `--no-verify`.
- **Hooks.** Run `scripts/install-hooks.sh` once after you clone.
- **Functional style.** Pure logic in `Core/` with tests. Thin shell adapters.
- **No secrets.** No team IDs, certificates, keys, or `.p8`/`.p12` files in git.
  `Local.xcconfig` is git-ignored.
- **Naming.** Display name is `MinimAltTab` (app bundle, menu, dialogs, README and docs prose,
  user-facing script messages). Technical names stay lowercase `minimalttab` (bundle ID, repo,
  targets, folders, Swift module, Logger subsystem, beads prefix).
- **Own processes only.** Never act on a process that you did not start. Never
  `pkill` or `killall` by name. Stop a process by its recorded PID. Scripts that
  start or stop MinimAltTab, or run e2e, take the run lock (`docs/TESTING.md`).
- **E2E by default.** Agents verify behaviour with `scripts/e2e.sh`. Never write
  to `/tmp`; use `$TMPDIR` or the worktree `build/` folder.
- **Scope.** Do only the issue. Put new ideas in the backlog epic `mtt-ale`.

## Continuous improvement

- Run an incident retro after every incident, a step check when an issue
  closes, and an epic retro when an epic closes. See `docs/ai/RETRO.md`.
- A fresh retro agent that did not do the work writes incident and epic retros.
- Each action item becomes a beads issue with label `process`. The owner
  chooses which to adopt; adopted items follow the normal implement and review
  flow; the orchestrator closes the others with the reason.
- A meta-retro checks the retro process: once after the first retro, in every
  epic retro, and when an incident comes back. A fresh agent runs it.

## Git profile for this repo

Implementer agents may commit, push their own branch, and open a PR.
Only the orchestrator merges PRs and closes beads issues.

## Scripts

All helper scripts live in `scripts/` (see `scripts/README.md` when it exists).
Prefer a script over an ad-hoc command. If a task repeats, add a script.

# Agent Instructions

This project uses **bd** (beads) for issue tracking. Run `bd prime` for full workflow context.

> **Architecture in one line:** Issues live in a local Dolt database
> (`.beads/dolt/`); cross-machine sync uses `bd dolt push/pull` (a
> git-compatible protocol), stored under `refs/dolt/data` on your git
> remote — separate from `refs/heads/*` where your code lives.
> `.beads/issues.jsonl` is a passive export, not the wire protocol.
>
> See [sync-concepts](https://github.com/gastownhall/beads/blob/main/docs/core-concepts/sync-concepts.md)
> for the one-screen overview and anti-patterns (don't treat JSONL as the
> source of truth; don't `bd import` during normal operation; don't
> reach for third-party Dolt hosting before trying the default).

## Quick Reference

```bash
bd ready              # Find available work
bd show <id>          # View issue details
bd update <id> --claim  # Claim work atomically
bd close <id>         # Complete work
```

## Non-Interactive Shell Commands

**ALWAYS use non-interactive flags** with file operations to avoid hanging on confirmation prompts.

Shell commands like `cp`, `mv`, and `rm` may be aliased to include `-i` (interactive) mode on some systems, causing the agent to hang indefinitely waiting for y/n input.

**Use these forms instead:**
```bash
# Force overwrite without prompting
cp -f source dest           # NOT: cp source dest
mv -f source dest           # NOT: mv source dest
rm -f file                  # NOT: rm file

# For recursive operations
rm -rf directory            # NOT: rm -r directory
cp -rf source dest          # NOT: cp -r source dest
```

**Other commands that may prompt:**
- `scp` - use `-o BatchMode=yes` for non-interactive
- `ssh` - use `-o BatchMode=yes` to fail instead of prompting
- `apt-get` - use `-y` flag
- `brew` - use `HOMEBREW_NO_AUTO_UPDATE=1` env var

<!-- BEGIN BEADS INTEGRATION v:1 profile:minimal hash:cdcea925 -->
## Beads Issue Tracker

This project uses **bd (beads)** for issue tracking. Run `bd prime` to see full workflow context and commands.

### Quick Reference

```bash
bd ready              # Find available work
bd show <id>          # View issue details
bd update <id> --claim  # Claim work
bd close <id>         # Complete work
```

### Rules

- Use `bd` for ALL task tracking — do NOT use TodoWrite, TaskCreate, or markdown TODO lists
- Run `bd prime` for detailed command reference and session close protocol
- Use `bd remember` for durable project facts — not per-tool memory files, which fragment across accounts; keep per-operator preferences in your harness's own memory

**Architecture in one line:** issues live in a local Dolt DB; sync uses `refs/dolt/data` on your git remote; `.beads/issues.jsonl` is a passive export. See https://github.com/gastownhall/beads/blob/main/docs/core-concepts/sync-concepts.md for details and anti-patterns.

## Agent Context Profiles

The managed Beads block is task-tracking guidance, not permission to override repository, user, or orchestrator instructions.

- **Conservative (default)**: Use `bd` for task tracking. Do not run git commits, git pushes, or Dolt remote sync unless explicitly asked. At handoff, report changed files, validation, and suggested next commands.
- **Minimal**: Keep tool instruction files as pointers to `bd prime`; use the same conservative git policy unless active instructions say otherwise.
- **Team-maintainer**: Only when the repository explicitly opts in, agents may close beads, run quality gates, commit, and push as part of session close. A current "do not commit" or "do not push" instruction still wins.

## Session Completion

This protocol applies when ending a Beads implementation workflow. It is subordinate to explicit user, repository, and orchestrator instructions.

1. **File issues for remaining work** - Create beads for anything that needs follow-up
2. **Run quality gates** (if code changed) - Tests, linters, builds
3. **Update issue status** - Close finished work, update in-progress items
4. **Handle git/sync by active profile**:
   ```bash
   # Conservative/minimal/default: report status and proposed commands; wait for approval.
   git status

   # Team-maintainer opt-in only, unless current instructions forbid it:
   git pull --rebase
   git push
   git status
   ```
5. **Hand off** - Summarize changes, validation, issue status, and any blocked sync/commit/push step

**Critical rules:**
- Explicit user or orchestrator instructions override this Beads block.
- Do not commit or push without clear authority from the active profile or the current user request.
- If a required sync or push is blocked, stop and report the exact command and error.
<!-- END BEADS INTEGRATION -->

<!-- BEGIN BEADS CODEX SETUP: generated by bd setup codex -->
## Beads Issue Tracker

Use Beads (`bd`) for durable task tracking in repositories that include it. Use the `beads` skill at `.agents/skills/beads/SKILL.md` (project install) or `~/.agents/skills/beads/SKILL.md` (global install) for Beads workflow guidance, then use the `bd` CLI for issue operations.

### Quick Reference

```bash
bd ready                # Find available work
bd show <id>            # View issue details
bd update <id> --claim  # Claim work
bd close <id>           # Complete work
bd prime                # Refresh Beads context
```

### Rules

- Use `bd` for all task tracking; do not create markdown TODO lists.
- Run `bd prime` when Beads context is missing or stale. Codex 0.129.0+ can load Beads context automatically through native hooks; use `/hooks` to inspect or toggle them.
- Keep durable project facts in Beads via `bd remember` rather than in per-tool memory files, which fragment across accounts; per-operator preferences belong in your harness's own memory.

**Architecture in one line:** issues live in a local Dolt DB; sync uses `refs/dolt/data` on your git remote; `.beads/issues.jsonl` is a passive export. See https://github.com/gastownhall/beads/blob/main/docs/core-concepts/sync-concepts.md for details and anti-patterns.
<!-- END BEADS CODEX SETUP -->
