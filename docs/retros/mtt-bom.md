# Step checks: mtt-bom

One entry per closed issue. Written by scripts/close.sh. Format: docs/ai/RETRO.md.

## 2026-12-31 mtt-bom.2: Core: keep created and seen window elements that the AX list omits (unit tests)
- Went wrong: bd blocked the claim because of the link mtt-bom.2 to mtt-bom.1; the implementer removed the link with permission
- Slowed us: The first check.sh call hit the 10-minute shell timeout
- Change: nothing

## 2026-12-31 mtt-bom.3: AppWorker: add the element from kAXWindowCreatedNotification to known
- Went wrong: The first review found a duplicate-row bug (two created notifications); fixed before merge.
- Slowed us: The vale hook rejected the first commit; the 72-character subject limit rejected a later one.
- Change: nothing

## 2026-12-31 mtt-bom.6: Docs: all windows, always (PLAN, GOTCHAS, README FAQ)
- Went wrong: The first review found a README overclaim; fixed before merge.
- Slowed us: check.sh runs took over 10 minutes with many agents in parallel.
- Change: nothing
