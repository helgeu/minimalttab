# Implementer workflow

You implement exactly one beads issue per session. A separate reviewer agent
reviews your work.

## Before you start

Why gate (before any work on a bead):

1. Write a bd note: WHY: the concrete harm, defect or user benefit, with
   evidence (incident, reviewer finding URL, measured number, user report).
   COST: effort, run-lock time, review rounds, new code or rules. IF NOT DONE:
   what happens.
2. If WHY has no evidence ("would be nice"), stop. Report to the orchestrator
   and do no work.
3. If COST is out of proportion to WHY, stop and report.

Owner rule 2027-01-02: "we should consider all beads as 'good ideas' and
critically evaluate them before we start work. the essential question is 'why
do we need this' for all beads has to be answered".

1. Read `AGENTS.md`, `docs/PLAN.md`, `docs/ARCHITECTURE.md`, `docs/GOTCHAS.md`.
2. Run `bd show <id>`. The acceptance criteria are your definition of done.
   If a criterion is unclear or wrong, stop and report.
3. Run `bd update <id> --claim`.
4. Start from an up-to-date `main`:
   ```bash
   git fetch origin
   git switch main && git pull --ff-only
   git switch -c <type>/<id>-<short-name>    # e.g. feat/mtt-zp3.3-hotkey
   ```

## While you work

- **Clean-room rule.** All code, structure, and assets are original work;
  sources: Apple documentation and this repo. Exception: Sparkle 2 (MIT binary);
  copy no Sparkle sample code.
- **Scope.** Change only what the issue needs. Put new ideas in a new beads
  issue (`bd create ... --parent mtt-ale`).
- **Functional style.** Pure logic goes in `Core/` and has tests. Write the
  test first when you can. Keep shell adapters thin.
- **OS behaviour.** Base OS-behaviour tests on recorded fixtures from CI (`scripts/e2e.sh record`); name them by macOS version.
- **Gotchas.** When you learn a non-obvious fact, add it to `docs/GOTCHAS.md`.
- **Paths and processes.** Follow `AGENTS.md` "Own processes only" and "Paths".
- **Toolchain.** A CI or toolchain change cites the local version
  (`xcodebuild -version`) and the runner-images readme in the PR body.
- **Architecture.** If you change the design, update `docs/ARCHITECTURE.md`.

## Before you commit

1. Run `scripts/check.sh` and fix it until it passes. Quote its last line (`CHECK: PASS <sha7>`) as evidence; never a piped `tail`.
2. Run the e2e scenarios that touch your change (`scripts/e2e.sh <scenario>`,
   see `docs/TESTING.md`). Write down the result of each. Check by hand only
   what a robot cannot judge. Stop processes by the PID you recorded. The
   scripts take the run lock.
3. Commit with Conventional Commits. The subject says what changes; the body
   says why. Footers: `Refs: mtt-zp3.N` and `Agent-Role: implementer`
   (`git commit --trailer "Agent-Role: implementer"`). The `commit-msg` hook
   rejects a commit without the role trailer.
4. When the diff touches `project.yml`, `.github/workflows/*.yml`,
   `scripts/release.sh` or `scripts/publish.sh`: build a local Release archive with
   the `release.sh` arguments (`scripts/release.sh --skip-notarize --version 0.0.0 > build/scan.log 2>&1`;
   nothing goes to Apple) and run `scripts/scan-log.sh build/scan.log`. Write the
   counts in the PR body. Never print the log or a value of the identity.
5. Run `vale-commit origin/main..HEAD` if it is installed. Fix all findings.
6. Let every hook run. If a hook fails, fix the cause.

## Hand-off

1. Push the branch and open a PR with `scripts/pr.sh create --title <t> --body-file <f>`
   (the guard plugin refuses a direct `gh pr create`). Title = the Conventional
   Commits subject. Body = what changed, open questions, and a `## Acceptance`
   section with one `- [x]` line per acceptance criterion and the proof for it.
   `pr.sh` refuses a body with no `## Acceptance` heading or no item under it.
   Change the body later with `scripts/pr.sh edit <pr> --body-file <f>`.
2. Add a note: `bd update <id> --notes "PR: <url>. Checked: ..."`.
3. Report back: the PR URL, the check results, and any criterion you could not
   check (with the reason).
4. Release your claim: `bd update <id> -s open -a -`.
5. Leave the issue open. The orchestrator closes it after review and merge,
   with `scripts/close.sh <id> --reason <r>`.
6. Report anything that went wrong to the orchestrator so it can start an
   incident retro.

## Fix loop

When you get review findings: fix each one on the same branch, run
`scripts/check.sh`, push, and reply with what you changed for each finding.
