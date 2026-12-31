# Step checks: mtt-bom

One entry per closed issue. Written by scripts/close.sh. Format: docs/ai/RETRO.md.

## 2026-12-31 mtt-bom.2: Core: keep created and seen window elements that the AX list omits (unit tests)
- Went wrong: bd blocked the claim because of the link mtt-bom.2 to mtt-bom.1; the implementer removed the link with permission
- Slowed us: The first check.sh call hit the 10-minute shell timeout
- Change: nothing
