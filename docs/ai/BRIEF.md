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
- Work in your own worktree (`.worktrees/<name>`), the main checkout (read-only),
  and `$TMPDIR`. Search only inside these folders. Run `find` and `rg` only on
  these folders, never on `/`.
- Read only your own worktree, `$TMPDIR`, and `gh` and `bd` output. Ask the
  orchestrator for anything else, such as another agent's files or shell output.
- Act only on processes that you started. Stop a process by its recorded PID.
- Start and stop MinimAltTab and run e2e only through the scripts. They take the run lock.
- Ask the orchestrator to show any UI on the owner's Mac.
- Create worktrees without `-f`. If the branch or folder exists, stop and report.
- Claims about past actions: quote the source first.
- Report anything that went wrong.
```

## Rules for the orchestrator

- Run one GUI agent at a time. It owns the app instance, the screen, and the
  keyboard. Give parallel agents code and unit-test work.
- Add the model: Sonnet for implementation and merges; Opus for planning,
  reviews, and retros.
