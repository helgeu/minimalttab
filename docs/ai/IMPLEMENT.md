# Implementer workflow

You implement exactly one beads issue per session. You do not review your own
work. A separate reviewer agent does that.

## Before you start

1. Read `AGENTS.md`, `docs/PLAN.md`, `docs/ARCHITECTURE.md`, `docs/GOTCHAS.md`.
2. Run `bd show <id>`. The acceptance criteria are your definition of done.
   If a criterion is unclear or wrong, stop and report. Do not guess.
3. Run `bd update <id> --claim`.
4. Start from an up-to-date `main`:
   ```bash
   git fetch origin
   git switch main && git pull --ff-only
   git switch -c <type>/<id>-<short-name>    # e.g. feat/mtt-zp3.3-hotkey
   ```

## While you work

- **Clean-room rule.** Do not open, search, or copy anything from alt-tab-macos
  or other GPL window switchers. Use Apple documentation and this repo only.
- **Scope.** Change only what the issue needs. Put new ideas in a new beads
  issue (`bd create ... --parent mtt-ale`). Do not build them.
- **Functional style.** Pure logic goes in `Core/` and has tests. Write the
  test first when you can. Keep shell adapters thin.
- **Gotchas.** When you learn a non-obvious fact, add it to `docs/GOTCHAS.md`.
- **Architecture.** If you change the design, update `docs/ARCHITECTURE.md`.

## Before you commit

1. Run `scripts/check.sh`. It must pass. Do not push red code.
2. Run the e2e scenarios that touch your change (`scripts/e2e.sh <scenario>`,
   see `docs/TESTING.md`). Write down the result of each. Check by hand only
   what a robot cannot judge. Process rule: act only on processes that you
   started, by PID. Never `pkill` by name. Use the run lock (the scripts do).
3. Commit with Conventional Commits. The subject says what changes; the body
   says why. Footer: `Refs: mtt-zp3.N`.
4. Run `vale-commit origin/main..HEAD` if it is installed. Fix all findings.
5. Never use `--no-verify`. If a hook fails, fix the cause.

## Hand-off

1. Push the branch and open a PR with `gh pr create`. Title = the Conventional
   Commits subject. Body = what changed, how you checked each acceptance
   criterion, and open questions.
2. Add a note: `bd update <id> --notes "PR: <url>. Checked: ..."`.
3. Report back: the PR URL, the check results, and any criterion you could not
   check (with the reason).
4. Do not close the issue. The orchestrator closes it after review and merge.

- Report anything that went wrong to the orchestrator so it can start an
  incident retro.

## Fix loop

When you get review findings: fix each one on the same branch, run
`scripts/check.sh`, push, and reply with what you changed for each finding.
