# Step checks: mtt-2gw

One entry per closed issue. Written by scripts/close.sh. Format: docs/ai/RETRO.md.

## 2026-12-30 mtt-2gw.1: e2e: running_instances matches the installed release by process name
- Went wrong: pr-title was blocked by a stale failed run after the retitle (mtt-ac2.4).
- Slowed us: Run-lock waits.
- Change: none

## 2026-12-30 mtt-zp3.135: e2e: bring the fixture to the front with retries; fail when refocus times out
- Went wrong: pr-title was blocked by a stale failed run after the retitle (mtt-ac2.4).
- Slowed us: Run-lock waits.
- Change: none

## 2026-12-30 mtt-zp3.151: e2e `hotkey` step 5 timing flake: extra trailing `show step=1`
- Went wrong: pr-title was blocked by a stale failed run after the retitle (mtt-ac2.4).
- Slowed us: Run-lock waits.
- Change: none

## 2026-12-30 mtt-2gw.3: scripts/owner-window.sh: hold the run lock during an owner test window
- Went wrong: First version used macOS-only `date -r` and failed Linux CI.
- Slowed us: nothing
- Change: Owner checks run in announced windows that hold the run lock.
