# Retro workflow

You run one retrospective per session. You find root causes and turn them into
checkable process changes. Implementers make the changes later.

## Who

A fresh agent that did not do the work under review. For the orchestrator's
own incidents, the orchestrator also starts a separate agent.

Exception: the orchestrator writes the three-line step check. Incident and
epic retros go to a fresh agent.

The owner can start a retro at any time by saying "retro".

Step checks per closed issue stop (owner, 2027-01-01). Incident and epic
retros continue.

## Triggers and depth

| Trigger | Depth | File |
|---|---|---|
| **Incident**: something broke, a rule was broken, the owner was disturbed or blocked, a false test result, a false statement | Short entry: what happened, impact, root cause, change | Append to the day file `docs/retros/YYYY-MM-DD.md`. Use `YYYY-MM-DD-<slug>.md` only for an extra file on a busy day |
| **Step check**: a beads issue closes | Three lines: what went wrong, what slowed us, what to change. Write a line for each answer that has content | Run `scripts/close.sh`; it appends to `docs/retros/<epic-id>.md` |
| **Epic retro**: an epic closes | Full retro across all entries: patterns, and a check that earlier action items worked | `docs/retros/YYYY-MM-DD.md` (or `YYYY-MM-DD-<epic-id>.md`) |

## Meta-retro

A meta-retro checks the retro process itself. It answers:

- Were the root causes correct? Use later evidence to confirm them.
- Did adopted actions stop the incident from coming back?
- Is the routine light enough that agents do it? Count the step checks
  written and the incident retros started.
- Did the retro review catch the errors in the retro?
- Which action items are closed, and which are stuck?

Triggers:

1. Once after the first retro (2026-12-28) is merged. It covers that retro and
   its review loop.
2. As a fixed section of every epic retro.
3. When an incident comes back after an action that was meant to stop it.

Who: a fresh agent that did not write or review the retro under assessment.
It names this in the section.

Output: a "Meta-retro" section in the day file or the epic file. Findings
become `process` beads issues and follow the same owner approval flow.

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
2. **Find the root cause.** Ask "why" until you reach a process gap; name the
   process, keep people out of it. Group incidents by cause.
3. **Propose mechanisms.** Prefer a template, script guard, check, or checklist
   to a reminder. Give 1–3 changes per root cause, each with a checkable result.
4. **Write the entry** with the template below.
5. **Create action items**:
   `bd create "<title>" -t chore -p <0-3> --parent <epic> -l process -d "<why> See docs/retros/<file>." --acceptance "<checkable>"`.
   Reference an existing issue when one already tracks the change.
6. **Open a PR**: branch `docs/retro-<date>` (add `-<slug>` for a second retro that day), commit
   `docs: add retrospective for <topic>`, run `scripts/check.sh` and
   `vale-commit`, push, `gh pr create`, wait for green CI. Merging follows the
   `AGENTS.md` "Merge gate".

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
## Meta-retro (after the first retro, in every epic retro, and when an incident comes back)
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
- Use plain language (Simplified Technical English). Use app names only;
  leave out window titles, file names and personal data.
- Work in the repo (including `.worktrees/`) and `$TMPDIR`.
- Read data through `gh`, `bd`, and git; the orchestrator runs the app and e2e.
- The brief for a retro agent has the safety block of `docs/ai/BRIEF.md`.
