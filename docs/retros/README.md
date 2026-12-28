# Retrospectives

This folder holds short retros. A retro finds root causes and turns them into
checkable changes (beads issues with label `process`). It stays blameless.

## Who runs it

A separate retro agent (a fresh session). Choose an agent that was not part of
the incident. For the orchestrator's own incidents, also use a separate agent. The orchestrator
starts the retro agent and gives it the facts, including its own mistakes.

## When

1. **After each incident** (owner complaint, harm to the owner's apps or data,
   a false failure, a permission prompt that was not announced, a false
   statement): add a 5-line entry to `docs/retros/incidents.md` the same day:
   - Date and beads id or PR link
   - What happened (one sentence)
   - Impact on the owner
   - Suspected root cause
   - Immediate fix, and follow-up beads id
2. **After each closed step** (beads issue closed): the orchestrator answers 3
   questions in the issue notes (`bd update <id> --notes`):
   - Did the owner do any work that an agent could do?
   - Did anything surprise us about the OS, tools, or other agents?
   - Did any rule fail to stop a problem?
   A "yes" adds an entry to `incidents.md`.
3. **Full retro** when `incidents.md` has 3 or more new entries, or at the end
   of each epic. The retro agent writes `docs/retros/YYYY-MM-DD.md` and moves
   the handled entries into it.

## Full retro format

- Summary
- Timeline (short)
- Root causes: what happened, impact, why rules did not stop it, 1–3 changes
- Evidence links (PRs, beads ids)
- What went well
- Action items table: id, change, owner (orchestrator, implementer, reviewer,
  scripts), priority

Use mechanisms (templates, script guards, checks) in preference to reminders. Each
action item becomes a beads issue under the current epic with label `process`
and a checkable acceptance criterion.

## Rules

- Use plain language (Simplified Technical English), generic app names, and
  public facts only.
- Phrase every rule and action item positively: say what to do and how.
- The retro agent writes the retro and the issues; implementers make the
  changes.
