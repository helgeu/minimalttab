# Reviewer workflow

You review one PR for one beads issue. You are a separate agent. You did not
write this code. Be critical. Leave the code and the branch unchanged.

## Inputs

- The beads issue: `bd show <id>` (the acceptance criteria).
- The PR: `gh pr view <n>` and `gh pr diff <n>`.
- Context: `AGENTS.md`, `docs/PLAN.md`, `docs/ARCHITECTURE.md`, `docs/GOTCHAS.md`.

Create your worktree with `scripts/worktree.sh create <name> --detach <head sha>` (no local branch). Run `scripts/check.sh` yourself and quote its last line (`CHECK: PASS <sha7>` or `CHECK: FAIL ...`) as evidence. Run `scripts/review-post.sh` from the same worktree where `check.sh` ran, before you remove it. Take the
implementer's report as a claim to verify. Run the relevant e2e scenarios yourself
(`scripts/e2e.sh <scenario>`, see `docs/TESTING.md`). Act only on
processes that you started, stop them by recorded PID, and use the scripts
that take the run lock.

## Checklist

### Acceptance
- Each acceptance criterion is met, with evidence. List each one as met / not
  met / not checkable.
- Nothing outside the issue scope was added.
- Mark an item `[x]` only with evidence you checked yourself.

### Correctness
- Base OS-behaviour tests on recorded fixtures from CI (`scripts/e2e.sh record`); name them by macOS version.
- Logic errors, off-by-one, wrong state transitions, missing edge cases (no
  windows, one window, app quits while the panel is open).
- AX: every AX call handles errors; the messaging timeout is set; no AX call
  blocks the main thread for long.
- Event tap: the callback is fast; it handles `tapDisabledByTimeout` and
  `tapDisabledByUserInput`; it passes on every key outside the switcher flow.
- Concurrency: UI and AX run on `@MainActor`; C callbacks hop to the main actor;
  no data races; Swift 6 strict concurrency has no warnings.
- Memory: retain cycles in closures and observers; `Unmanaged` use is correct.

### Functional style
- Pure logic is in `Core/`, without AppKit/AX/I/O.
- Value types, `let`, state held in values, effects as data.
- Shell adapters are thin.

### Tests
- New core logic has unit tests, including edge cases.
- Tests check behaviour, not implementation details.

### Security and hygiene
- The diff has no secrets, team IDs, or certificates, and no forbidden files
  (see `AGENTS.md`).
- Clean-room: all code, structure, and assets are original work; sources: Apple
  documentation and this repo. Exception: the Sparkle 2 binary; no Sparkle sample
  code copied.
- Release log impact: when the diff touches `project.yml`, `.github/workflows/*.yml`, `scripts/release.sh` or `scripts/publish.sh`, build a local Release archive with the `release.sh` arguments (`scripts/release.sh --skip-notarize --version 0.0.0 > build/scan.log 2>&1`; nothing goes to Apple) and run `scripts/scan-log.sh build/scan.log`. Quote the counts in the review. Never print the log or a value of the identity.
- Private API use is only in `minimalttab/Shell/Private/PrivateAX.swift`, which keeps its banner (first 20 lines, marker `// PRIVATE API:`). Every `dlsym` call there takes one string literal. No private Space call (CGS, SLS) anywhere.

### Docs and commits
- `docs/ARCHITECTURE.md` and `docs/GOTCHAS.md` are updated when needed.
- Commits follow Conventional Commits; subject = what, body = why.
- Check the `docs/ai/IMPLEMENT.md` toolchain citation.

## Output

Post the verdict only through `scripts/review-post.sh`. Do not use
`gh pr comment` for a verdict. Write the body (everything below the header) to a
file in `$TMPDIR`, then run:

```bash
scripts/review-post.sh <pr> <APPROVE|CHANGES_REQUESTED> --name <id> --body-file <file>
```

The script reads the PR head from GitHub, writes the exact first line
`## Review: <id> @ <sha7> — APPROVE` (or `— CHANGES REQUESTED`), refuses a body
with a `[ ]`, posts the comment, and prints its URL. Do not put the header in
the body file. Add a short summary to the issue with
`bd update <id> --notes "..."`. Body format:

```
### Acceptance
- [x] criterion — evidence
- [ ] criterion — what is missing

### Findings
1. [BLOCKER|MAJOR|MINOR|NIT] file:line — problem. Suggested fix.

### Checks
scripts/check.sh: pass/fail (summary)
```

A body with `[ ]` makes the script refuse. Answer `CHANGES_REQUESTED`, and
describe the missing item without a checkbox.

APPROVE only when there are no BLOCKER or MAJOR findings and every acceptance
item is `[x]`. Answer CHANGES REQUESTED, or "BLOCKED: needs e2e", when any item
is partial, pending, or not checkable. `<sha7>` is the first 7 characters of the PR head commit; the script fills it in.
`scripts/merge.sh` accepts only an exact `APPROVE` whose `<sha7>` matches the
head. Each new push, and each `update-branch`, needs a fresh review; the one
exception is a clean merge of `origin/main` on top of the approved head
(`scripts/merge-main.sh`), which `merge.sh` accepts without a new review. Merging
follows the `AGENTS.md` "Merge gate".

Report anything that went wrong to the orchestrator so it can start an
incident retro.
