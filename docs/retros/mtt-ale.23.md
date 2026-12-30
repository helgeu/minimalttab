# Step checks: mtt-ale.23

One entry per closed issue. Written by scripts/close.sh. Format: docs/ai/RETRO.md.

## 2026-12-30 mtt-ale.23.3: Auto-update 2: setup-update-key.sh stores the EdDSA key as a CI secret
- Went wrong: The first test used macOS-only `stat` and `lsof`, and the Linux lint job caught it.
- Slowed us: One review round.
- Change: none
