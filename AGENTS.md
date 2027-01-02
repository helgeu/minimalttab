# MinimAltTab — agent guide

A minimal macOS window switcher (Option+Tab) in Swift. Menu bar app, MIT. Clean-room: all code, structure, and assets are original work; sources: Apple documentation and this repo (exception: Sparkle 2, see Hard rules).

## Read first

| File | Use |
|---|---|
| `.agents/skills/resume/SKILL.md` | Start of every session: run `scripts/resume.sh`. It prints owner rules, RESUME notes, PR state, and the balance. |
| `docs/PLAN.md` | Spec, decisions, step order. The resume point. |
| `docs/ARCHITECTURE.md` | Modules, functional core / imperative shell, code style |
| `docs/GOTCHAS.md` | Known traps. Add to it when you learn one. |
| `docs/ai/IMPLEMENT.md` | Workflow for implementer agents |
| `docs/ai/REVIEW.md` | Workflow and checklist for reviewer agents |
| `docs/ai/RETRO.md` | Workflow for retro agents |
| `docs/ai/BRIEF.md` | Brief template and safety block for every agent brief |
| `docs/ai/OWNER-ACTIONS.md` | Announce-and-wait steps for actions that show UI |

## Hard rules

Write every rule in positive form: say what to do and how ("use `$TMPDIR` for
scratch files"), not what to avoid.

- **Clean-room.** All code, structure, and assets are original work; sources:
  Apple documentation and this repo. One declared exception: Sparkle 2, a
  third-party MIT binary (owner: "allow sparkle", 2026-12-30). Write our own
  code from Sparkle's API reference and copy no Sparkle sample code. Sparkle's
  LICENSE ships in the app (`minimalttab/Resources/Acknowledgements.txt`).
  Second declared exception: one private accessibility function that returns an
  accessibility element for a window that the public window list omits, found
  through the window list of the system (owner, 2027-01-01, verbatim: "there is
  no other solution than allow private. do investigate. take a note that this
  code then has to be superclean and not throw this kind of undocumented code
  around. so it has to be ONE place only and clearly marked."). Reason: macOS
  hides windows of other desktops from the public accessibility list while a
  full-screen desktop is active. The spike `mtt-bom.14` measures the exact name,
  signature, and input; the banner of the one file records them. The exception
  covers this one function only; any other private symbol needs a new owner
  decision recorded here. Keep every private symbol name of this function in ONE
  file, marked at the top with a banner that says it is undocumented API, why it
  is needed, the macOS versions tested, what happens when the symbol is missing,
  what was measured, and what came from public knowledge. Look the symbol up at
  run time with `dlsym`; when it is missing, the app behaves as without the
  exception. The owner's ban on private Space calls stays.
  Allowed sources for this function: Apple documentation, this repo,
  measurements on the owner's Mac, and the publicly known behaviour of the
  function (its name, arguments, and token layout as reported by the developer
  community), confirmed by measurement here. Copy no code and no comments from
  other projects.
  The existing private call `_AXUIElementGetWindow`
  (documented in `docs/PLAN.md` "Private API") moved into the same file
  (`minimalttab/Shell/Private/PrivateAX.swift`) with unchanged behaviour
  (`mtt-bom.15`).
- **Separate review.** A new reviewer session reviews the code. The agent that
  wrote it hands over.
- **One issue, one branch, one PR.** Branch from up-to-date `main`. Squash-merge.
- **Gate.** Run `scripts/check.sh` before every commit and push. Fix the cause
  when a hook fails.
- **Hooks.** Run `scripts/install-hooks.sh` once after you clone.
- **Functional style.** Pure logic in `Core/` with tests. Thin shell adapters.
- **No secrets.** Keep team IDs, certificates, keys, and `.p8`/`.p12` files out
  of git. `Local.xcconfig` is git-ignored. Show the signing identity name, team
  ID and certificate IDs only as counts or placeholders, in PRs, bd notes,
  reports and local shell output (no task needs the value). Pipe a command that
  can print them into `scripts/redact.sh`, or a log into `scripts/scan-log.sh`.
  The guard plugin refuses `codesign -d*`, `security find-identity`,
  `scripts/release.sh --dry-run` and `gh run view --log` without that pipe.
- **Naming.** Display name is `MinimAltTab` (app bundle, menu, dialogs, README and docs prose,
  user-facing script messages). Technical names stay lowercase `minimalttab` (bundle ID, repo,
  targets, folders, Swift module, Logger subsystem, beads prefix). The Debug build adds the
  suffix `.dev` to the bundle ID and is named `MinimAltTab Dev` (file `MinimAltTab Dev.app`) (see `docs/GOTCHAS.md`).
- **Own processes only.** Act only on processes that you started. Stop a
  process by its recorded PID, not by app name. Start and stop MinimAltTab and run e2e through
  the scripts; they take the run lock (`docs/TESTING.md`).
- **Paths.** Work in the repo, in `.worktrees/<name>` (one worktree per branch),
  and in `$TMPDIR`. Put scratch builds in the worktree `build/` folder.
  Every path outside these folders causes an owner prompt. The guard plugin
  (`.opencode/plugins/guards/`) normally gives each agent session its own
  `$TMPDIR`, `<system temp>/opencode-agents/<session>/`. When it cannot match a
  command to its session, the folder is `cwd-<worktree name>`, shared by the
  agents of that worktree. A worktree made before the plugin change keeps the
  shared system temp folder. No `$TMPDIR` is secret: the guard allows the whole
  system temp folder, so another agent can read it. Use unique file names, read
  only your own `$TMPDIR`, and hand results over through PR comments, bd notes,
  or files in the worktree.
- **E2E by default.** Verify behaviour with `scripts/e2e.sh`.
- **Scope.** Do only the issue. Put new ideas in the backlog epic `mtt-ale`.
- **Briefs.** The orchestrator copies the safety block of `docs/ai/BRIEF.md`
  verbatim into every brief.
- **Owner actions.** Before any action that shows UI, a prompt, or needs the
  owner's hands, follow [`docs/ai/OWNER-ACTIONS.md`](docs/ai/OWNER-ACTIONS.md).
- **Plain language.** Define each technical term once, with a one-line plain
  meaning. Say each point once.
- **Claims about past actions.** Quote the source (your earlier message or
  command) first. If the claim was wrong, start with "I was wrong".
- **Merge gate.** A Haiku merge agent merges a PR on the orchestrator's
  instruction, or GitHub auto-merge merges it. Merge only PRs with every
  acceptance item checked `[x]`, a reviewer APPROVE for the current head, and
  no unchecked items. Count a review comment only when its author is listed in
  `.github/review-authors` on `origin/main` (the repo is public, so any user can
  post a review header), and count the PR body only when the PR author is listed
  there. Pin the merge to that head commit. Required checks
  depend on the merge mode; see `docs/PLAN.md` "Merge modes". Merges go through
  `scripts/merge.sh`. This is the one home of the merge rule. Owner-approved
  2026-12-29: an APPROVE for an earlier head A also covers head H when every
  commit from A to H is a merge of a commit on `origin/main` with no manual
  edits (tree equals `git merge-tree --write-tree`); `scripts/merge-main.sh <pr>`
  makes such a merge.
  Exception (owner, 2027-01-01): the Homebrew cask PR in `helgeu/homebrew-tap` merges with `gh pr merge <n> -R helgeu/homebrew-tap --squash --match-head-commit <sha>` after the audit check is green; `merge.sh` does not serve that repo.

## Orchestrator role

The orchestrator coordinates. It briefs agents, relays results, asks the owner,
and keeps beads current. Agents do all investigation, code, docs, scripts,
merges, and CI watching. The orchestrator agent's permissions enforce this role
(`opencode.jsonc`).
Before the orchestrator briefs an agent for a bead, the Why gate must be answered (owner rule 2027-01-02).

Every commit carries a footer `Agent-Role: <role>`. Roles: `implementer`,
`reviewer`, `merger`, `retro`, `planner`, `orchestrator`, `owner`. The
`commit-msg` hook and a CI check enforce it.

- Sonnet: implementation.
- Haiku: merges.
- Opus: planning, reviews, and retros. An Opus planning agent plans.
- Beads items for the owner have titles that start with "Your decision:" or
  "Your action:".

## Continuous improvement

- Run an incident retro after every incident and an epic retro when an epic
  closes. Step checks per closed issue stop (owner, 2027-01-01). See
  `docs/ai/RETRO.md`.
- A fresh retro agent that did not do the work writes incident and epic retros.
- Each action item becomes a beads issue with label `process`. The owner
  chooses which to adopt; adopted items follow the normal implement and review
  flow; the orchestrator closes the others with the reason.
- A meta-retro checks the retro process: once after the first retro, in every
  epic retro, and when an incident comes back. A fresh agent runs it. This
  agent did not write or review the retro under assessment.

## Git profile for this repo

Implementer agents may commit, push their own branch, and open a PR.
Merges follow the "Merge gate" rule above. The orchestrator closes beads issues.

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
