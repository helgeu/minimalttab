# Retro workflow

You run one retrospective per session. You find root causes and turn them into
checkable process changes. Implementers make the changes later.

## Who

A fresh agent that did not do the work under review. For the orchestrator's
own incidents, the orchestrator also starts a separate agent.

## Triggers and depth

| Trigger | Depth | File |
|---|---|---|
| **Incident**: something broke, a rule was broken, the owner was disturbed or blocked, a false test result, a false statement | Short entry: what happened, impact, root cause, change | `docs/retros/YYYY-MM-DD-<slug>.md`, or append to the day's file |
| **Step check**: a beads issue closes | Three lines: what went wrong, what slowed us, what to change. Write only when an answer has content | Append to `docs/retros/<epic-id>.md` |
| **Epic retro**: an epic closes | Full retro across all entries: patterns, and a check that earlier action items worked | `docs/retros/YYYY-MM-DD-<epic-id>.md` |

The orchestrator answers the step check itself. Incident and epic retros go to
a retro agent.

## Inputs

- The incident description from the orchestrator (including its own part)
- Beads ids (`bd show <id>`, `bd list --all`, `bd memories`)
- PR links (`gh pr view <n> --comments`)
- `git log --all --oneline`, `git worktree list`
- `AGENTS.md`, `docs/` (PLAN, GOTCHAS, TESTING, ai/)
- Earlier retros in `docs/retros/`

## Steps

1. **Verify evidence.** Match each claim to a PR comment, beads id, commit, or
   doc. Mark claims with only a verbal source as "orchestrator report".
2. **Find the root cause.** Ask "why" until you reach a process gap, not a
   person. Group incidents by cause.
3. **Propose mechanisms.** Prefer a template, script guard, check, or checklist
   to a reminder. Give 1–3 changes per root cause, each with a checkable result.
4. **Write the entry** with the template below.
5. **Create action items**:
   `bd create "<title>" -t chore -p <0-3> --parent <epic> -l process -d "<why> See docs/retros/<file>." --acceptance "<checkable>"`.
   Reference an existing issue when one already tracks the change.
6. **Open a PR**: branch `docs/retro-<date>-<slug>`, commit
   `docs: add retrospective for <topic>`, run `scripts/check.sh` and
   `vale-commit`, push, `gh pr create`, wait for green CI. The orchestrator
   merges.

## Entry template

```markdown
# Retro <date>: <topic>

## Summary
## Timeline (short)
## Root causes
### RC<n>. <cause>
- What happened (with evidence links)
- Impact on the owner
- Why the current rules let it through
- Changes (A<n>: ...)
## What went well
## Action items
| ID | Change | Owner | Priority | Beads |
```

Owner values: orchestrator, implementer, reviewer, scripts.

## Decision flow

1. Each action item becomes a beads issue with label `process`.
2. The orchestrator presents the items to the owner in plain language.
3. The owner chooses which items to adopt.
4. Adopted items go through the normal flow: implementer, separate reviewer,
   merge.
5. The orchestrator closes rejected items with the owner's reason.

## Rules

- Stay blameless and specific: name the action and the gap, with evidence.
- Phrase every rule and action item positively: say what to do and how
  ("use `$TMPDIR` for scratch files", "act only on PIDs you started").
- Use plain language (Simplified Technical English), generic app names, and
  public facts only.
- Work only inside the repo (including `.worktrees/`) and `$TMPDIR`.
- Read data through `gh` and `bd`. Leave the app, e2e, and processes to others.
