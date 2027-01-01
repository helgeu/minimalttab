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
| [2026-12-31-mtt-zp3.md](2026-12-31-mtt-zp3.md) | Epic retro and meta-retro | v1 epic mtt-zp3 |
| [mtt-zp3.md](mtt-zp3.md) | Step checks | Closed issues of mtt-zp3, incl. mtt-zp3.110 |
| `mtt-ale.md`, `mtt-ale.23.md`, `mtt-ale.31.md`, `mtt-jar.md`, `mtt-2gw.md`, `mtt-ac2.md`, `mtt-cse.md`, `mtt-zp3.53.md`, `mtt-zp3.110.3.md`, `mtt-bom.md` | Step checks | One file per epic or parent issue. Step checks stop after 2027-01-01 (owner) |
