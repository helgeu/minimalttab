# Step checks: mtt-zp3.110

One entry per closed issue. Written by scripts/close.sh. Format: docs/ai/RETRO.md.

## 2026-12-29 mtt-zp3.110.1: Telemetry sink, privacy types, window-read, cache and panel decorators (diagnose missing windows)
- Went wrong: First e2e attempt refused because another app held focus
- Slowed us: Waited for the GUI slot held by PR #25
- Change: CI e2e for PRs (mtt-ale.14)
