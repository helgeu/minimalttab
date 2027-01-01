# Plan: all windows, always (mtt-bom)

Owner decision 2026-12-31, verbatim: "All windows always." Option+Tab lists every
window of every app: other Spaces, other displays, full-screen Spaces, minimized
windows, and windows of hidden apps. A window never leaves the panel because it is
on another Space.

## Evidence

- 2026-12-31 17:07 (bead mtt-bom): a full-screen Brave Space was the active Space on
  the left display. A fresh `--dump-windows` had 10 rows. Slack (1), Teams (2),
  Outlook (1), about 14 Brave windows, one Ghostty and one Preview window were
  missing. CG listed them off-screen with real sizes at x<0 (left display).
- 2026-12-31 ~17:15 (orchestrator relay): the owner left full screen and changed
  nothing else. A fresh dump had 29 rows; the live panel had 28. Slack, Teams
  (Chat), Outlook (Inbox) and 14 Brave windows were back.
- 2026-12-31 (planner, `scripts/compare-windows.sh 5`, no full-screen Space
  active): every app `ok` except Brave `missing` (cg=16/6, dump=15; browser popups
  give false `missing`, see `docs/TESTING.md`).
- 2026-12-30 (`scripts/e2e.sh offspace`, GOTCHAS): with 2 of 4 fixture windows in
  full screen, `kAXWindowsAttribute` listed only the window of the current Space.
  AX elements held from before still answered role and title. Raising a held
  element switched Space. A closed window gave -25202.

So the loss correlates with "a full-screen Space is active", not with "another
Space" in general.

Live test 2026-12-31 ~17:20 (planner, read-only, owner in the full-screen Brave
Space; Brave window 9532 is 3008x1692 at x=-3008, on-screen). Sources: CG
`optionAll` (layer 0, at least 100x100), a fresh `--dump-windows` (11 rows; it is a
fresh `kAXWindowsAttribute` read per app), and the `ax.read` log of fresh Dev
instances at 17:17-17:18 (other agents' runs).

| App | CG on | CG off (real size) | Dump (fresh AX) | `ax.read` 17:14 (no full screen) | `ax.read` 17:17 (full screen) |
|---|---|---|---|---|---|
| Brave | 2 (9532 full screen, 19261 its 3008x143 bar) | 14 (1469-2542 wide) + 5 ghosts 544x306 at one frame | 1 (9532) | 16 | 3 |
| Slack | 0 | 1 (4580) + 500x500 ghost | 0 | 1 | 0 |
| Teams | 0 | 2 (2164, 2179 800x600 at 0,0) + 500x500 ghost | 0 | 1 | 0 |
| Outlook | 0 | 1 (2123) + 500x500 ghost | 0 | 1 | 0 |
| Ghostty | 1 (2237) | 2 (19090; 3599 same frame as 2237) | 1 | - | - |
| Preview | 3 | 1 (1976) | 3 | - | - |
| Finder | 2 | 0 | 2 | - | - |

Result: in a full-screen Space, a fresh `kAXWindowsAttribute` read returns only the
windows that are on-screen (plus minimized and some off-screen ones such as
Calendar 1974). CG still lists every window, without titles (titles need Screen
Recording). `SCShareableContent` was not measured: the terminal and the dump app
hold no Screen Recording grant, and the safety rules forbid a grant prompt now.
The installed MinimAltTab was not running (no `process == "MinimAltTab"` log
lines), so the "long-running app drops known windows" half of hypothesis 1 is
still unmeasured; step 1 measures it.

## Root cause (from the code)

Windows are never read; they are not read and then dropped.

1. `AppWorker.refresh()` (`minimalttab/Shell/Windows/AppWorker.swift:210-259`) is the
   only source of window elements. It reads `kAXWindowsAttribute` (line 214). While a
   full-screen Space is active, apps return only windows of that Space (evidence
   above), so other windows are not in `elements`.
2. `offSpaceEntries(listed:)` (lines 263-283, rule `Core/OffSpaceKeep.swift`) keeps
   only windows in `known`, which is filled by earlier `refresh()` calls. A window
   that the worker never saw is not in `known`, so nothing keeps it.
3. The worker gets its first list in `start()` (line 72), at app start or when an
   app launches. If that moment is inside a full-screen Space (the 17:07 dump is
   such a fresh start), the worker never sees those windows.
4. Nothing reads again when the active Space changes. `AppWorker` refreshes only on
   AX notifications (lines 11-18, 387-403). No code observes
   `NSWorkspace.activeSpaceDidChangeNotification` (search of `minimalttab/`: no hit).
   So a window stays missing until its app sends some other notification while the
   user is on a Space where AX lists the window.
5. `kAXWindowCreatedNotification` hands the new window element to the callback
   (line 401), but the callback drops it and calls `requestRefresh()`. If the
   window opens on a Space that AX does not list, the refresh does not find it.
6. `apply(.windowsReplaced)` (`Core/WindowCache.swift`) replaces the windows of the
   pid with the worker list; it adds no loss of its own. `WindowRules.isSwitchable`
   filters on role and subrole only.

Hypotheses from the orchestrator:

| # | Hypothesis | Status |
|---|---|---|
| 1 | In a full-screen Space, AX lists only that Space's windows, and the cache then removes them | First half: fits all evidence. Second half: the code keeps a known window while its role read succeeds (`OffSpaceKeep`); removal needs -25202, a destroyed notification, 5 min of -25204, or >64 per app. Unproven for the live app. Step 1 tests it. |
| 2 | The start-up read ran during the full-screen Space | Proven for the 17:07 dump (fresh process). Root cause items 2-4. |
| 3 | The panel reads only the active display's Space | No code filters by display or Space (`WindowCache`, `WindowRules`, `PanelDisplay`). Rejected unless step 1 shows it. |

## Options

| Option | Finds | Cannot find | Focus on another Space | Cost | Risk |
|---|---|---|---|---|---|
| a. Keep every seen element (exists: `OffSpaceKeep`) plus read again on Space change, on created notifications, and on app activation | Every window that AX listed once, in any Space the user visited since the app started; windows created anywhere (element from the notification) | A window the user has not seen on a listed Space since start, while a full-screen Space stays active | Held element: AXRaise plus app activate switches Space (measured 2026-12-30, offspace) | A read of all apps per Space change (one AX list per app, on worker queues; measure, budget 50 ms) | Low. Public API only. Ghosts: none (AX role and subrole filter, as today) |
| b. `kAXWindowsAttribute` lists other-Space windows | Today: most apps list windows of other normal Spaces (2026-12-31 compare-windows: all ok); fixture lists only the current Space in full screen | Windows while a full-screen Space is active (evidence above) | As a | None | Not a fix alone; it is the source that a uses |
| c. `CGWindowListCopyWindowInfo(.optionAll)` rows with no AX element | Window number, owner pid, frame, layer of every window | Title (needs Screen Recording, which the product does not hold); an AX element to raise. The join for listed windows uses `_AXUIElementGetWindow`, which PLAN allows ("Private API" row) | Only app activate: macOS goes to some window of the app, not the chosen one | CG call about 2.7 ms median (PR #87 review) | High: CG off-screen rows include ghosts (Brave 20+, fixture 64x64 and 500x500 duplicates). Rows without title or a sure focus |
| d. ScreenCaptureKit `SCShareableContent` | Windows on all Spaces with ids and titles | AX element | As c | Screen Recording permission plus a prompt | High: new permission; same ghost and focus problems |
| e. Private SPI (remote-token AX elements, CGS Space calls) | Everything | - | Exact | - | CGS Space calls stay banned: owner rule "missing windows agree: no private API" (2026-12-30). The remote-token AX element part is allowed by the owner on 2027-01-01: see option f |

## Recommendation: option a

Reasons: it uses public API, it keeps the existing proven keep rule, it shows no
ghosts, and each listed row has a real element that focuses the exact window and
switches Space. The rest gap (a window never visible to AX since start while a
full-screen Space stays active) closes as soon as the user leaves the full-screen
Space once; step 1 measures whether a gap remains. The owner closed the remaining
gap on 2027-01-01 with option f (see below); option c is rejected.

## Option f: private AX element for a window the public list omits (owner allowed 2027-01-01)

Owner, verbatim: "there is no other solution than allow private. do investigate.
take a note that this code then has to be superclean and not throw this kind of
undocumented code around. so it has to be ONE place only and clearly marked."

Idea: the window list from `CGWindowListCopyWindowInfo` lists windows that AX omits.
One private function (candidate `_AXUIElementCreateWithRemoteToken`) returns an AX
element for such a window. The spike mtt-bom.14 measures the name, signature, and
input, and how a window of the list maps to an element. Public AX calls then read
role, subrole, and title. Public `AXRaise` plus app activate raise the window. This
closes the gap of option a (a window never seen) and avoids the ghosts and missing
titles of option c.

Constraints (the implement bead mtt-bom.15 builds all of them):

1. One file names the private symbol. Proposed path:
   `minimalttab/Shell/Private/PrivateAX.swift`. A banner at the top says: undocumented
   API, why it is needed, the macOS versions tested, what happens when the symbol is
   missing, what was measured, and what came from public knowledge.
2. Sources: Apple documentation, this repo, measurements on the owner's Mac, and the
   publicly known behaviour of the function, confirmed by measurement. Copy no code
   and no comments from other projects.
3. Look the symbol up at run time with `dlsym`. Do not link it at build time.
4. When the symbol is missing or a call fails, fall back to today's behaviour (option a).
5. Keep only elements with role `AXWindow` and subrole standard (or a minimized or
   hidden dialog, existing rule), so CG ghosts never appear.
6. Guard: `scripts/check-guards.sh` fails when a private symbol name, `dlsym`,
   `@_silgen_name`, or `RTLD_` appears outside the allowed file. It scans
   `minimalttab/`, `mtte2e/`, and `mttFixture/`, ignores `//` comments, and has a
   self-test with a fixture file.
7. Unit test for the fallback: with the symbol missing, the window list equals the
   list of option a.
8. Proposal: move `_AXUIElementGetWindow` (today
   `minimalttab/Shell/Private/WindowNumber.swift`) into the same file, so the
   guard has one allowed path. Decide in mtt-bom.15; then update
   `docs/ARCHITECTURE.md` and `docs/ai/REVIEW.md`.
9. No private Space API. The ban on CGS and SLS Space calls stays.

## Steps (beads under mtt-bom, P1, in order)

1. Measure the three cases (owner window, no code). See "Owner session" below.
   Records per case: dump rows per app, live `ax.read windows=` lines, `cache.gap`.
2. `Core`: pure rule `SpaceRefresh` (or extend `OffSpaceKeep`): given a known list,
   a new AX list, and a set of elements from created notifications, return the
   merged list. Unit tests: a created element that the list omits is kept; a seen
   element the list omits is kept (existing tests stay green). Only the created-window test fails on old code; the seen-window test already passes.
   Files: `minimalttab/Core/`, `minimalttabTests/`.
3. Shell: `AppWorker` adds the element from `kAXWindowCreatedNotification` to `known`
   before the refresh. Files: `AppWorker.swift`.
4. Shell: extend the existing `didActivateApplicationNotification` observer at
   `WindowCacheStore` (it refreshes that app) and add one observer of
   `NSWorkspace.activeSpaceDidChangeNotification` that calls `requestRefresh()` on
   every worker. Telemetry event `space.changed` with refresh latency. Files:
   `WindowCacheStore.swift` (or a new `SpaceObserver.swift`), `docs/OBSERVABILITY.md`.
5. e2e scenario `fullscreen-start`: start the fixture, put 2 windows in full screen,
   make a full-screen window the active Space, then start MinimAltTab; leave full
   screen by AX (`AXFullScreen` false, as `offspace` does); the dump must list all
   4 fixture windows. Files: `scripts/e2e.sh`, `mtte2e/main.swift`. Collides with
   mtt-zp3.160 (edits dump and e2e files now): start after it merges.
6. Docs: update PLAN "Windows" and "Off-Space windows" rows, GOTCHAS, README FAQ
   (drop "some apps report only the current Space" where the fix covers it).
7. Owner check (manual, same session format as step 1): repeat the three cases on
   the fixed build.

## Owner session (one announced window, about 10 minutes)

The orchestrator announces it per `docs/ai/OWNER-ACTIONS.md`. The agent runs
`scripts/compare-windows.sh 5` and `scripts/logs.sh` between owner actions.

Case A, full-screen Space active (first case):
1. Owner: leave all full screen. Agent: dump (baseline rows per app).
2. Owner: put one Brave window in full screen and stay in that Space.
3. Agent: fresh dump (tests hypothesis 2) and the live panel log `panel.shown`
   `listed=` plus `ax.read windows=` per app (tests hypothesis 1 for the live app).
4. Owner: press Option+Tab once; say which apps are missing.
5. Owner: leave full screen. Agent: dump and panel again.

Case B, other normal Spaces: Owner moves one Slack and one Teams window to desktop
2 and one Ghostty window to desktop 3 (Mission Control), stays on desktop 1.
Agent: dump and panel. Owner: switch to desktop 2, Option+Tab, choose the Ghostty
window: report whether macOS switches to desktop 3.

Case C, other display: Owner moves one Outlook window to the other display's
other Space. Agent: dump and panel. Owner: choose it in the panel; report whether
it comes front.

What to read: per app, dump count before versus during versus after; live
`ax.read pid=<pid> windows=<n>` (drop means AX omits); `cache.gap`; `panel.shown
listed=<n>`.

## Ghost windows

Option a takes rows only from AX elements with role `AXWindow` and subrole
standard (or a minimized or hidden dialog, existing rule). CG rows are never shown,
so CG ghosts (Brave off-screen rows) never appear. The `orderOut` rule (PR #123,
mtt-jar.8: held element gives -25202, drop it) stays as is.
