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

## 2026-12-30 mtt-2gw.5: Debug build file name MinimAltTab Dev.app so it is distinguishable in System Settings
- Went wrong: The owner's grant attempt removed the Debug entry because both builds had the same name.
- Slowed us: All e2e blocked until the re-grant.
- Change: Debug builds have their own name.

## 2026-12-31 mtt-2gw.7: check.sh gitleaks fails in every worktree because of PR #112's public key line
- Went wrong: A public key on one agent's branch failed gitleaks in every worktree, because check.sh scans all local refs.
- Slowed us: Two reviews ran check.sh in clean clones.
- Change: none yet; the scan-scope trade-off is noted on the bead

## 2026-12-31 mtt-2gw.6: e2e about fails when another app has a floating window (layer > 0)
- Went wrong: the PR conflicted in docs/TESTING.md and needed a re-review; e2e about failed twice on the merged head because the owner's terminal took the front (tracked in mtt-ale.28)
- Slowed us: manual merge and fresh review, about 30 min
- Change: nothing

## 2026-12-31 mtt-zp3.157: Dump and coverage: surface AX read failures instead of an empty list
- Went wrong: nothing
- Slowed us: check.sh format failure on the first run
- Change: nothing
