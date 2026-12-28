# Retrospectives

Purpose: the project improves itself after each problem. A retro finds root
causes and turns them into checkable changes (beads issues with label
`process`). It stays blameless.

Workflow, triggers, template, and decision flow: [docs/ai/RETRO.md](../ai/RETRO.md).

## Triggers

- **Incident retro** after every incident. Short entry in the day file `YYYY-MM-DD.md`.
- **Step check** when a beads issue closes. Three lines in `<epic-id>.md`.
- **Epic retro** when an epic closes. Full retro, and a check of earlier
  action items.
- **Meta-retro** checks the retro process itself: once after the first retro,
  in every epic retro, and when an incident comes back.

## Files

| File | Type | Topic |
|---|---|---|
| [2026-12-28.md](2026-12-28.md) | Incident retro (batch) | First two days: permissions, parallel agents, tests, communication |
