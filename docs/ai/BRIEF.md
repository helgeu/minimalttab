# Agent brief template

The orchestrator starts each agent with a brief. Every brief has the four
parts below. Copy the safety block verbatim.

## Brief parts

1. **Task.** The beads id, the goal, the acceptance criteria, and the files to read first.
2. **Workflow file.** `docs/ai/IMPLEMENT.md`, `REVIEW.md`, or `RETRO.md`.
3. **Safety block.** See below.
4. **Report.** The PR URL, per-criterion status, and anything that went wrong.

## Safety block (copy verbatim)

```markdown
## Safety block
- Read your own worktree (`.worktrees/<name>`), the main checkout, `$TMPDIR`,
  and `gh`, `bd`, and git output. Ask the orchestrator for everything else, such
  as another agent's files or shell output.
- Write in your own worktree and `$TMPDIR`. Reviewer and retro agents write
  only in `$TMPDIR`, plus `gh pr comment` and `bd` notes.
- Use `$TMPDIR` for scratch files.
- Use only your own worktree, the main checkout, and `$TMPDIR` as search roots
  for `find` and `rg`.
- Act only on processes that you started. Stop a process by its recorded PID.
- Start and stop MinimAltTab and run e2e only through the scripts. They take the run lock.
- Ask the orchestrator to show any UI on the owner's Mac.
- Create a worktree with `scripts/worktree.sh create <type>/<name>` (implementers)
  or `scripts/worktree.sh create <name> --detach <sha>` (reviewers). If the
  branch or folder exists, stop and report.
- Ask the orchestrator before any load or stress test; the owner must say OK first.
- Claims about past actions: quote the source first.
- The guard plugin normally gives each agent session its own `$TMPDIR`. It can
  fall back to one folder per worktree, and an old worktree keeps the shared
  system temp folder. No `$TMPDIR` is secret from other agents. Use unique file
  names, read only your own `$TMPDIR`, and hand results over through PR
  comments, bd notes, or files in the worktree.
- End every commit message with the footer line `Agent-Role: <role>` (your
  role: implementer, reviewer, merger, retro, planner, orchestrator, or owner). The
  `commit-msg` hook checks it. Add it with `git commit --trailer "Agent-Role: <role>"`.
- Report anything that went wrong.
```

## Rules for the orchestrator

- Run one GUI agent at a time. It owns the app instance, the screen, and the
  keyboard. Give parallel agents code and unit-test work.
- Choose the model by the split in `AGENTS.md` "Orchestrator role".
- Build every brief with `scripts/brief.sh <role> <id> [--pr <n>]`. It copies the safety block from this file.
