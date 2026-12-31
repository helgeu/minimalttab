# Step checks: mtt-jar

One entry per closed issue. Written by scripts/close.sh. Format: docs/ai/RETRO.md.

## 2026-12-30 mtt-zp3.140: Keep the last good title, minimized and subrole values while an app is busy
- Went wrong: nothing
- Slowed us: Run-lock waits with many parallel agents.
- Change: none

## 2026-12-30 mtt-zp3.80: Start-up seeding deadline can override early user focus changes
- Went wrong: nothing
- Slowed us: Run-lock waits with many parallel agents.
- Change: none

## 2026-12-30 mtt-zp3.156: Panel: keep the frame inside the screen when 12 rows + more-lines exceed the visible height
- Went wrong: nothing
- Slowed us: Run-lock waits.
- Change: none

## 2026-12-30 mtt-zp3.11: Daily-driver hardening
- Went wrong: nothing
- Slowed us: Run-lock waits.
- Change: none

## 2026-12-30 mtt-zp3.75: Display setting: remember the choice per display setup
- Went wrong: nothing
- Slowed us: Owner decision round.
- Change: none

## 2026-12-30 mtt-zp3.74: Display setting follow-ups: background-app focus and stale focus centre
- Went wrong: nothing
- Slowed us: Owner decision round.
- Change: none

## 2026-12-31 mtt-jar.10: Menu bar icon: a one-colour dog head outline instead of the two-window symbol
- Went wrong: The first question about the icon was answered with a wrong premise (we thought the icon was hidden).
- Slowed us: nothing
- Change: none

## 2026-12-31 mtt-zp3.110.4: Telemetry: app.launched not logged for apps registered at start-up
- Went wrong: the bug was filed against build 332edae, which predates the fix
- Slowed us: nothing
- Change: nothing

## 2026-12-31 mtt-jar.12: Unminimize wait: drain stale signals; end in 50 ms slices without a deminiaturize subscription
- Went wrong: nothing
- Slowed us: run lock waits and one Ghostty focus failure during e2e
- Change: nothing

## 2026-12-31 mtt-jar.8: Ghost windows: apps that hide with orderOut (e.g. Slack Cmd+W) stay listed — add fixture orderout command + e2e check
- Went wrong: the run lock and foreign instances blocked e2e runs several times
- Slowed us: run lock waits
- Change: nothing

## 2026-12-31 mtt-jar.19: PermissionMenu tests: cover every macOS pane, not only macOS 26
- Went wrong: nothing
- Slowed us: check.sh runs took over 10 minutes with many agents in parallel
- Change: nothing

## 2026-12-31 mtt-jar.16: Window cache: tag each read result with its run so a late result from an old worker after stop then start is ignored
- Went wrong: nothing
- Slowed us: check.sh runs took over 10 minutes with many agents in parallel
- Change: nothing

## 2027-01-01 mtt-jar.21: PermissionMenuTests: add macOS 27.1 case to the pane table
- Went wrong: nothing
- Slowed us: check.sh runs took over 10 minutes with many agents in parallel
- Change: nothing

## 2027-01-01 mtt-jar.22: Window cache: test that WindowCacheStore drops a late worker result of an older run
- Went wrong: nothing
- Slowed us: check.sh runs took over 10 minutes with many agents in parallel
- Change: nothing

## 2027-01-01 mtt-jar.23: SeedDeadline: rename to RunGeneration; it now stamps worker results, not only the seed timer
- Went wrong: nothing
- Slowed us: check.sh runs took over 10 minutes with many agents in parallel
- Change: nothing

## 2027-01-01 mtt-jar.25: WindowCacheStoreTests: focus test fails (XCTUnwrap) when there is no frontmost app, e.g. headless CI; use XCTSkip
- Went wrong: nothing
- Slowed us: check.sh runs took over 10 minutes with many agents in parallel
- Change: nothing

## 2027-01-01 mtt-jar.24: WindowCacheStore: rename runGenerationSeconds back to seedDeadlineSeconds; it is the seed timer delay
- Went wrong: nothing
- Slowed us: check.sh runs took over 10 minutes with many agents in parallel
- Change: nothing

## 2027-01-01 mtt-jar.3: Window cache review findings (PR #91)
- Went wrong: nothing
- Slowed us: check.sh runs took over 10 minutes with many agents in parallel
- Change: nothing
