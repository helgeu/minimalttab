# Testing

## Test layers

| Layer | Who runs it | What it checks | Where |
|---|---|---|---|
| Unit | Everyone, automatic | Pure logic in `Core/` | `scripts/check.sh`, CI |
| E2E (end to end) | Agents (implementer **and** reviewer), by script | Real keys, real windows, real logs | `scripts/e2e.sh` |
| Owner | The owner | Feel and UX only (speed, look, comfort) | `scripts/run.sh` |

E2E is the default way for agents to check behaviour. An implementer runs the
scenarios that touch the change. A reviewer runs them again. The owner checks
only what a robot cannot judge. A failed e2e scenario becomes a bug issue.

## Prerequisites for e2e

1. A GUI session. Someone must be logged in. The scenarios bring the fixture
   window to the front for a few seconds.
2. **`mtte2e.app` and `MinimAltTab Dev.app` hold the permission, not the terminal.**
   On macOS 27.3 the pane is System Settings, Privacy & Security, **System &
   App Protection Override** (it was Device Control and Data Access on 27.0 to
   27.2). Click +, pick the app, choose **Override System Protections** (not
   Choose Apps: it blocks key events and window reads), confirm, enter the
   password. Do this once for `build/Build/Products/Debug/mtte2e.app` and once
   for `build/Build/Products/Debug/MinimAltTab Dev.app`. The terminal (Ghostty) needs no grant. Remove Ghostty
   from System & App Protection Override (and from Device Control and Data
   Access if it is still listed). Source:
   https://support.apple.com/en-us/149699
3. Why: macOS gives the permission to the "responsible" app. A process that a
   terminal starts counts as the terminal, so every process in that terminal
   would inherit the grant. The scripts start both apps through LaunchServices
   (`open -n -g -j -W -a <app> --stdout/--stderr <file> --args ...`, see
   `run_as_app` in `scripts/lib.sh`), so each app is its own responsible app.
   The app writes its exit code to the file of `--result-file`; the script
   returns it. The app also writes its PID. After `MTT_APP_TIMEOUT` seconds
   (default 60) the script waits up to `MTT_PID_GRACE` seconds (default 10) for
   that PID file, stops the app by that PID and returns 124; `e2e.sh`
   also stops running apps that have a PID file when it exits (Ctrl-C or a failed check).
   The grace is the protection for a slow launch. An app that is still silent after the
   grace is not stopped when `e2e.sh` exits: the cleanup runs `stop_app_runs` once and
   then deletes the run folders (residual gap). The helper app has no other backstop;
   for the MinimAltTab instance the next `scripts/stop.sh` stops a late start by its exact binary path. `MTT_E2E_DIRECT=1` runs the binary in the calling process (CI).
4. Check the permission:
   ```bash
   source scripts/lib.sh; run_e2e trusted    # {"trusted":true}, exit 0
   ```
   If it prints `false`, `scripts/e2e.sh` stops with exit code 3. It names the
   app and prints the Settings path.
5. Tools: Xcode, `xcodegen`, `shellcheck`, `gitleaks` (see `CONTRIBUTING.md`).

## Commands

```bash
scripts/e2e.sh smoke      # fixture, activate, keys, modifiers, minimize, dump schema
scripts/e2e.sh hotkey     # Option+Tab behaviour and logs (starts MinimAltTab)
scripts/e2e.sh windows    # minimized and hidden flags in --dump-windows
scripts/e2e.sh mru        # most-recent-first order after focus changes
scripts/e2e.sh panel      # running app lists windows that were never focused
scripts/e2e.sh offspace   # 2 fixture windows in full screen (own Spaces): held AX elements still answer, cache keeps them, a closed window drops
scripts/e2e.sh fullscreen-start  # MinimAltTab starts in a full-screen Space; after full screen ends, all 4 fixture windows are cached and in a fresh dump (owner window: needs a real full-screen Space)
scripts/e2e.sh orderout   # fixture hides a window with orderOut: the cache drops it; shown again, it returns
scripts/e2e.sh nowindow   # fixture closes its last window and keeps running: no cache entry; setting off (`-showAppsWithoutWindows NO`): the panel lists windows only; setting on: one extra row that goes away when the fixture opens a window
scripts/e2e.sh coverage   # two fixture apps: normal, minimized, hidden windows are in the dump
scripts/compare-windows.sh  # real session: CG windows vs dump per app (read-only, no titles)
scripts/e2e.sh switch     # Option+Tab then release focuses the other window
scripts/e2e.sh toggle3    # quick toggle with 3 windows
scripts/e2e.sh multiapp   # Option+Tab across two fixture apps
scripts/e2e.sh panelspeed # key-to-panel time (100 ms target reported)
scripts/e2e.sh hiddenapp  # Option+Tab to a window of a hidden app
scripts/e2e.sh telemetry  # one panel open logs cache.snapshot, panel.shown, ax.read
scripts/e2e.sh diagnostics # --dump-diagnostics after one panel open: panel_shown_total 1, a switch_panel_seconds_count of 1 or more, # EOF
scripts/e2e.sh startup    # start-up order of stacked fixture windows
scripts/e2e.sh record     # record AX state of the fixture into build/records
scripts/e2e.sh updates    # Debug build: the update menu items are disabled with the off line; Copy Diagnostics is enabled; no Sparkle or network log line
scripts/e2e.sh update     # Debug build with a test key: an old build finds a newer entry in a local signed appcast (127.0.0.1), ignores an older one, rejects a foreign signature
scripts/e2e.sh about      # one click on About MinimAltTab puts the panel in front (only layer-0 windows count; the fixture shows a floating window), also after two quick clicks (6 rounds)
scripts/e2e.sh screenshot # PNG of the panel in $TMPDIR/opencode (fixtures; MTT_SHOT_LIVE=1: real windows). Needs Screen Recording for mtte2e.app
scripts/fixture.sh start Alpha,Beta    # fixture by hand; also: text, quit, ...
scripts/stop.sh                        # stop the instance this worktree started
```

Each run builds the app and the harness first. Output on success ends with
`e2e <scenario>: PASS`. A failure prints `e2e FAIL: ...` and exits 1. A missing
permission exits 3. When the owner or another app types, clicks or scrolls during a run, it prints `e2e INCONCLUSIVE (environment, not a product failure): <reason>` and exits 5 (see "Safety" rule 7). A foreign Debug instance of MinimAltTab (another worktree) exits 4 (see "Safety"). A run from a copy of the tree exits 6 (see "Safety" rule 8). The owner's installed release does not block e2e.

## Screenshot of the panel

`scripts/e2e.sh screenshot` opens the panel with Option+Tab, holds Option for 8 s, and saves a PNG of the
panel window only. The PNG has native (Retina) resolution and no shadow. It is for the README and release
images. The default shows 4 fixture windows and writes `$TMPDIR/opencode/panel.png`. With `MTT_SHOT_LIVE=1`
it shows the real windows of the owner and writes `panel-live.png` (titles are private: do not publish it
before the owner checks it). `MTT_SHOT_OUT=<path>` sets the output file.

The capture is `mtte2e capture (--window-id <id> | --pid <pid>) --out <png>` (ScreenCaptureKit).
`mtte2e capture --check` prints the permission and exits 3 when it is missing. The command asks for the
permission only with `--request`.

One-time grant (the owner): System Settings, Privacy & Security, Screen & System Audio Recording
(named Screen Recording on older macOS). Click +, add `build/Build/Products/Debug/mtte2e.app`, switch it
on. Quit and reopen is not needed: every `mtte2e` call is a new process. The grant follows bundle ID
`io.github.helgeu.mtte2e` and the signing identity, like the Accessibility grant, so rebuilds keep it.
Never give it to the terminal. Without the grant the scenario exits 3 (`e2e BLOCKED`) before it opens any window.

## What the harness has

- **`mttFixture`** (`mttFixture/`): a small normal app. It opens one titled
  window per name (`--windows "Alpha,Beta"`; titles must be unique). Each window
  has an editable text view. It writes its PID to `build/fixture.pid`. It takes
  commands through a distributed notification: `minimize`, `unminimize`, `hide`,
  `unhide`, `close`, `open`, `busy`, `dialog`, `float` (a layer-3 window), `unfloat`, `clear-text`, `report-text`, `quit`. Every command carries
  the target PID, so fixtures of other worktrees ignore it.
- **`mtte2e`** (`mtte2e/`): the helper. One JSON object per call. Non-zero exit
  on failure. Add `--field <key>` to print one raw value.
  `trusted`, `keys <spec> --expect-front-pid <pid> [--delay-ms N]`, `modifiers`,
  `front`, `windows <bundle-id> [--pid N]`, `activate <bundle-id> [title]`,
  `fixture <action> [arg]`, `dump-window <title> --pid N` (reads a dump on stdin),
  `cg-windows` (regular apps with CoreGraphics window counts; no permission, no titles), `offspace-probe` and `fullscreen-exit-probe` (gate-file probes for `offspace` and `fullscreen-start`).
  Key tokens: `tab`, `e`, `opt-down`, `opt-up`, `opt-tab` (Option held around
  one key), `shift-tab`. The helper checks the whole spec before it posts.
- **`minimalttab --dump-windows`** (Debug builds only): prints the window cache
  as JSON (`schemaVersion`, `windows`, `mru`) and exits. It runs as its own
  process. Titles in the dump are real, so keep the output local. When an app's
  latest window read failed, or none finished, it prints `ax read failed: ...`
  lines on stderr, prints no JSON, and exits 3 (an empty list never hides a
  failure). `--allow-ax-failures` prints the JSON and exits 0 after the same
  report; `compare-windows.sh` and the e2e permission check use it.
  `--require-pid <pid>` (repeatable) makes only those pids count: a failed read in
  another app (a hung Slack, Teams or Brave) prints `note: ignored ax read failure: ...`
  and does not change the exit code. A required pid that does not run fails. `e2e.sh`
  passes the fixture pid(s) (`run_dump_required`), never the MinimAltTab pid.
- **`minimalttab --dump-diagnostics`** (Debug builds only): runs the app as usual, opens and closes the panel once, prints the Copy Diagnostics text (header, OpenMetrics, `evt=` lines of the last 15 minutes) on stdout and exits. It runs inside the app process because `OSLogStore(scope: .currentProcessIdentifier)` sees only its own process. The text has no window titles.

## A window seems to be missing from the panel

Run `scripts/compare-windows.sh [minutes]`. It is read-only and prints no titles. It compares each regular app's CoreGraphics windows with the dump and lists `ax.*` errors per app from the log. Verdict `missing` means fewer dump windows than on-screen CG windows. Browsers can show a false `missing`: their popups and tool windows are CG windows that the dump rightly drops.

### Known gaps

Full screen is scriptable for the fixture (`fixture fullscreen <title>` enters it; `AXFullScreen` false leaves it), so `offspace` and `fullscreen-start` cover a window in a full-screen Space. Moving a window to a chosen normal desktop or to another display is not scriptable, so no scenario covers a window there (see mtt-zp3.121 for Brave). `compare-windows.sh` shows them as off-screen CG windows. An off-screen CG window that the dump drops still gets `ok`, because it may be on another Space. Such a window can be missing from the panel (mtt-zp3.154): an app may return only current-Space windows to the Accessibility API, and there is no public API for the rest. Off-screen CG counts overcount (see GOTCHAS), so they do not prove it. The log event `cache.gap` (`docs/OBSERVABILITY.md`) may name such apps.

## Scenarios

| Scenario | What it asserts |
|---|---|
| `smoke` | The fixture starts. `activate` makes "Beta" the front window. `keys opt-down tab opt-up` exits 0. No modifier stays down (`modifiers`). Minimizing "Gamma" shows in `windows`. `--dump-windows` prints schema version 1. The status item of our own instance has a non-zero size and an on-screen position (`mtte2e status-item`); otherwise the check says "hidden by macOS". |
| `hotkey` | Starts MinimAltTab and waits for the log `evt=tap.created`. With the fixture in front: Option+Tab inserts no tab and logs `show step=1`, `commit step=1`, `hide`. Option+Tab x3 then Shift+Tab then release logs steps 1, 2, 3, 2 and `commit step=2`. Option+Tab then Esc logs `show step=1`, `hide`, inserts nothing in the fixture, and releasing Option logs nothing more. Plain Tab inserts a tab. Option+E gives `é` (it starts with `é`). |
| `windows` | After minimize: "Beta" has `isMinimized` true. After hide: all fixture windows have `isHidden` true. After unhide and unminimize: both flags are false. It prints all failures, then exits 1. |
| `mru` | Starts a dump in the background (`--dump-windows --settle 8`). Focusing "Alpha" then "Beta" gives `mru` order Beta, Alpha. A second dump, then focusing "Alpha", gives Alpha, Beta. |
| `panel` | Starts MinimAltTab and the fixture with Alpha and Beta. Minimizes Beta and fronts Alpha. Then `fixture.sh busy on` and `open` of Gamma, Delta and Epsilon: these new windows keep their AX role reads slow for 1.2 s, so MinimAltTab gets -25204 on the role read while the window list read works. After `busy off`, it fronts Alpha, presses Option+Tab and reads `cache.snapshot`. The fixture must have 5 cached windows (`per_app=<pid>:5`). With the old `AppWorker` it has 2. Then it opens 9 more fixture windows and presses Option+Tab again: `panel.shown` has `raw` of 14 or more, `listed` equal to `raw`, and `visible` between 12 and `listed`. The run fails when the fixture is not frontmost (another app took focus); run it again. |
| `coverage` | Starts two fixture apps (two PIDs): Alpha and Beta, Gamma and Delta. Minimizes Beta and Delta, then hides the second app. The dump must list all four with the right flags: Alpha normal; Beta minimized; Gamma hidden; Delta minimized and hidden. |
| `switch` | Starts MinimAltTab and the fixture with "Alpha" and "Beta". With Beta in front, Option+Tab and release makes Alpha the front window; so does the quick toggle after focusing Alpha, then Beta. With Alpha minimized, Option+Tab and release restores and fronts Alpha. Option+Tab, Tab, Shift+Tab and release also fronts Alpha. `keys` checks the front PID before each key event. |
| `toggle3` | Fixture with Alpha, Beta, Gamma. Focus Alpha, Gamma, Beta. Option+Tab and release fronts Gamma; a second one fronts Beta. |
| `multiapp` | Two fixture apps, one window each (Alpha and Gamma). Focus Alpha, then Gamma. Option+Tab fronts Alpha of the other app; the next one fronts Gamma. Then Delta opens in the first app without focus: it stays behind Alpha and Gamma (one Option+Tab fronts Alpha; Option+Shift+Tab from Alpha wraps to the last window, Delta). |
| `hiddenapp` | As `multiapp`, but the first app is hidden (`isHidden` true) before Option+Tab. The switch unhides it and fronts Alpha. |
| `panelspeed` | Key-to-panel: time from the Tab key post of Option+Tab until a window of MinimAltTab is on screen. "On screen" can be up to one frame (8 to 17 ms) before the panel is drawn. 5 cold presses (3 s idle before each) and 20 warm presses (300 ms apart). Prints min, median, p95 and max for cold, warm and all presses, and the first press after idle on its own (cold start: bead mtt-zp3.53.7). The 100 ms target is reported, not gated: a median above 100 ms prints `TARGET MISS` and exits 0. The scenario fails only when the median (all presses) is above 130 ms, the warm p95 is above 250 ms, the first press after idle is above 130 ms, or a press shows no panel within 2 s. The first press after idle is one sample, so it is also reported: above 100 ms it prints `TARGET MISS: first press after idle <ms> ms` and still passes. Each failure is a product timing miss, not a test bug. |
| `telemetry` | Starts MinimAltTab and the fixture. One Option+Tab opens the panel. `log show` for the instance has `evt=cache.snapshot` (with `untracked=`), `evt=panel.shown` (with `raw`, `listed`, `visible`), and `evt=ax.read`. `log show --signpost` has begin lines for `switch`, `list` and `render`, and an end line `shown`. No line shows `<private>`. |
| `diagnostics` | Starts the fixture with Alpha and Beta, then `MinimAltTab Dev.app --dump-diagnostics` as its own process (`run_as_app`). The app starts as usual, waits 2 s (`--settle <s>`), opens and closes the panel through the real effect path (the panel shows for 0.5 s), reads its own log store (`LogStoreReader`) and prints the Copy Diagnostics text. Exit code 0. The text has `minimalttab_panel_shown_total 1`, a `minimalttab_switch_panel_seconds_count` of 1 or more (from `evt=switch.end outcome=shown`), and `# EOF`. |
| `fullscreen-start` | Needs a real full-screen Space on an unlocked Mac (run it in an owner window). Starts the fixture with Alpha, Beta, Gamma, Delta. The probe `mtte2e fullscreen-exit-probe` holds the AX elements. Alpha and Beta go to full screen (Beta's Space is active), then MinimAltTab starts in that Space. The cached fixture windows of that moment are printed, not gated. Gated on the start side: the probe reads `AXFullScreen` of Beta while MinimAltTab runs; it must be `true`. The probe then sets `AXFullScreen` false on the held elements (the fixture toggle is the fallback for a window that stays in full screen). Gated after full screen ends: a new `cache.snapshot` (no new snapshot gives no count and fails) logs `per_app=<fixture pid>:4`, an `evt=space.changed` has an event time after the exit began, and a fresh `--dump-windows` lists all 4 titles. The probe lines (`AXFullScreen` before, write code and read-back per window) are printed at the end. The scenario removes its scratch folder in `$TMPDIR` on any exit. |
| `update` | An old build finds a new entry in a local appcast. The scenario makes an ed25519 test key in `$TMPDIR` (`openssl`; converted to Sparkle's base64 seed file; deleted on exit, never in git). It builds Debug with `MTT_TEST_ED_PUBLIC_KEY=<public key>` (CFBundleVersion 1) and checks `SUPublicEDKey` in the built app. It writes three appcasts (`sparkle:version` 999999, 0, and 999999 signed by a second key), signs the enclosure and the feed with `sign_update --ed-key-file`, and serves them from `127.0.0.1` with `python3 -m http.server` (port 0; the script records the PID and stops it by that PID in the exit trap). The feed override is the launch argument `-MTTUpdateFeedURL <url>` (a user default; Debug only). Case 1: the app starts and runs 10 s with automatic checks off and no probe: no `update.*` line, no `update.disabled` (the updater is on), and no request in the server log. Case 2: `--probe-update` (no UI; exit code in the result file) with the newer entry prints `evt=update.check`, `evt=update.found version=999999`, exits 0, the unified log has the same line, and the server saw one request. Case 3: the older entry gives `evt=update.none` and exit 0. Case 4: the newer entry signed by another key gives `evt=update.failed`, exit 1, and no `update.found`. App Transport Security needs no exception for `http://127.0.0.1` (measured). The scenario leaves the test-key build in `build/`; the next e2e run builds it again without the key. |
| `nowindow` | Starts MinimAltTab with `-showAppsWithoutWindows NO`, and the fixture with Alpha and Beta. After both windows close, the fixture still runs, the cache has no entry for it, and `panel.shown` has `listed` equal to `raw`. A new window returns the entry. Then MinimAltTab restarts with `-showAppsWithoutWindows YES`: with the fixture windowless, `listed` is at least `raw` + 1; after the fixture opens a window, `listed - raw` is one lower. Hand test (no key robot): with the setting on, choose the row of a windowless app (for example the fixture after `fixture.sh close`). The app comes to the front and opens a window (the fixture opens "Reopened"). |
| `startup` | Stacks the fixture windows (front to back: Beta, Gamma, Alpha), then runs a fresh `--dump-windows`. The fixture windows must appear in `mru` in that order. |

Status on 2026-12-30: `smoke` and `windows` pass (PR #89, macOS 27.3.1). The cache fixes
for minimized and hidden windows are merged.
The `é` check allows for layouts where Option+E gives `é` at once (for example
Norwegian). On such layouts the second `e` adds `e`.

To add a scenario, write `scenario_<name>` in `scripts/e2e.sh` and add the name
to the `case` list. Use `start_fixture_front`, `send_keys`, `fx text`, and
`soft_eq` or `assert_eq`.

## Logs

MinimAltTab logs with subsystem `io.github.helgeu.minimalttab`. Hotkey,
permission, and cache start-up messages use the notice level, so macOS keeps
them. Window titles are private.

```bash
/usr/bin/log show --style compact --last 5m \
  --predicate 'subsystem == "io.github.helgeu.minimalttab" AND category == "hotkey"'   # evt=hotkey.effect lines; use "tap" for tap.created
scripts/logs.sh      # live stream
```

In zsh, `log` is a shell builtin. Always type `/usr/bin/log`. Scripts do that.
Scenarios filter by `processID`, so lines of other instances never count.

## Safety rules

0. **The installed release can run.** `running_instances` in `scripts/lib.sh`
   lists only Debug builds (executable path ends in `/Debug/MinimAltTab Dev.app/...`).
   The owner keeps the release running. Both apps have an event tap on Option+Tab.
   The tap order is not measured (no release ran during the tests); a newer head-insert tap should see events first and swallow
   Option+Tab before the release does. If a hotkey check fails and a release
   runs, `e2e.sh` prints a note with its PID. Then ask the owner to quit it.
   Never stop it yourself.
   The fixture is brought to the front with up to 5 activations (`ensure_fixture_front`);
   it fails with a clear message when it stays behind another app.

1. **Key guard.** `mtte2e keys` needs `--expect-front-pid <pid>`. It checks that
   the frontmost app has that PID right before it posts. If the PID differs, it
   stops with an error and posts no key. The e2e scripts pass the PID of the fixture that they
   started. Held modifiers are always released, also on error, SIGINT, SIGTERM.
2. **Own processes only.** A script acts only on a process that it started, by
   PID (see `AGENTS.md` "Own processes only"). Stop a process with
   `terminate_pid` in `scripts/lib.sh`; `scripts/check-guards.sh` (in
   `check.sh`) fails on any other way to stop a process. The
   instance PID is in `build/instance.pid`; the fixture PID is in `build/fixture.pid`. Before a stop,
   the script checks that the PID runs the expected binary.
3. **Run lock (also the GUI lock).** `scripts/run.sh`, `scripts/stop.sh`,
   `scripts/fixture.sh` (except `pid`), and `scripts/e2e.sh` take one lock. The
   screen, keyboard and event tap are shared, so one GUI agent runs at a time.
   The lock is: the directory `minimalttab-run.lock` in the shared temp folder (`${SHARED_TMPDIR}` in `scripts/lib.sh`; an agent shell normally has its own `$TMPDIR` below it, so the lock does not use `$TMPDIR` there) (file `owner` holds
   `<pid> <script>`). It is outside the worktrees, so all worktrees share it.
   A second caller waits (default 60 s, `MTT_LOCK_WAIT`) and then fails with
   a message. A lock whose owner PID is dead is stale; the next caller removes it.
   If a lock stays and its owner is alive but stuck, read the owner in
   `minimalttab-run.lock/owner` in the shared temp folder and ask who runs it. Delete the lock
   only after the owner process has ended.
   **Instance lease.** `scripts/run.sh` releases the run lock when it ends, but the
   app that it started keeps running. `start_instance` also writes
   `minimalttab-instance.lease` in the shared temp folder (`<pid> <worktree>`); `stop.sh` removes it. A
   lease of a dead PID is stale and the next caller ignores it. `scripts/e2e.sh`
   takes the run lock only when no foreign instance runs. While one runs, e2e holds no lock
   (the holder needs it to stop its app), names the holder worktree, and polls
   for `MTT_LOCK_WAIT` seconds (default 60). The old lock format is unchanged.
   **Owner test window.** When the owner tests by hand, the orchestrator tells
   the owner when to test and starts `scripts/owner-window.sh --minutes N
   [--start <worktree>]` through an agent (N is 1 to 60). It takes the lock
   (waits for a holder and prints who), keeps a live process as owner, writes
   the end time to `minimalttab-run.lock/window-end` in the shared temp folder, and with
   `--start` runs the worktree `run.sh` under the lock. Start it detached:
   `nohup scripts/owner-window.sh --minutes 10 >"$TMPDIR/owner-window.log" 2>&1 &`.
   End it early with `scripts/owner-window.sh --end` (it stops the holder by
   its recorded PID). It also ends on timeout and on Ctrl-C; then it stops the
   instance that it started and releases the lock. A caller of `e2e.sh`,
   `run.sh`, `fixture.sh` or `stop.sh` prints "owner test window active until
   HH:MM" and waits until the window ends (plus `MTT_LOCK_MARGIN`, default
   30 s) instead of giving up after 60 s. Tests: `scripts/tests/owner-window.test.sh`.
4. **Foreign instance.** If a MinimAltTab runs that this worktree did not start
   (for example the owner's test instance), `run.sh` and the `hotkey` scenario
   refuse to start (`run.sh` exits 1; the `hotkey` scenario exits 4). Leave it running. A human quits it from the menu bar.
5. **Fixture titles in reports.** Use only the fixture titles (Alpha, Beta,
   Gamma) in PRs, notes, and reports. Keep real window titles local.
6. **Short scenarios.** The owner may be at the Mac, so keep each scenario short.
7. **INCONCLUSIVE needs proof of foreign input (exit 5).** On each failure, `e2e.sh` runs `mtte2e interference`. It compares the system-wide HID counters (`CGEventSource.counterForEventType`: key-down, mouse-down, scroll; no Input Monitoring needed) with the values at scenario start, minus the key-downs that the harness posted (a ledger file `build/e2e-posted-keys`, one line per posted key-down). Any foreign key press, click or scroll makes the run print `e2e INCONCLUSIVE (environment, not a product failure): <reason>` and exit 5. A foreign front app alone is a **FAIL**, with the hint `another app is in front (pid N)`: a switcher bug can bring the terminal to the front. `soft_eq` samples this at the first failed check. `panelspeed` also counts foreign input per press (own key-downs come from the poster counter). Not counted: mouse moves (a still mouse is not proven to give zero moves). Decision logic: `mtte2e/Interference.swift` (`judgeFailure`), test `minimalttabTests/InterferenceTests.swift`; shell path: `scripts/e2e-verdict.sh`, test `scripts/tests/e2e-verdict.test.sh` (stubbed helper).
8. **Only the main checkout and `.worktrees` run e2e.** `e2e.sh`, `run.sh`, `stop.sh`
   and `fixture.sh` call `require_checkout_root` (`scripts/lib.sh`). It refuses (exit 6)
   a folder that is not the top of a git checkout, a worktree outside
   `<main>/.worktrees`, and any folder inside the shared temp folder (a copy). A copy has no owner
   folder, so no script could stop the processes that it starts. Test: `scripts/tests/checkout-root.test.sh`.
   To run a changed tree, use `scripts/mutate.sh` (see "Mutation check" in `docs/ai/REVIEW.md`).
9. **No orphan after a slow start.** `start_instance` waits `MTT_START_WAIT` seconds
   (default 30) for the app and prints the facts when it times out (binary, code
   signature valid or not, `Local.xcconfig`; never the identity). `stop_own_instance`
   (`stop.sh` and the e2e cleanup) stops the recorded instance and every running instance of this
   worktree's exact binary path, also one that started after the timeout. In the main
   checkout this also stops a Dev app that the owner started by hand from that same build
   path (same owner, same folder). An instance of another worktree is never touched.
   `scripts/worktree.sh remove` refuses while a process runs from that folder: stop it first
   with `scripts/stop.sh` and `scripts/fixture.sh quit` from that worktree. Tests:
   `scripts/tests/start-instance.test.sh`, `scripts/tests/run-as-app.test.sh`, `scripts/tests/worktree.test.sh`.

## Troubleshooting

| Symptom | Cause and fix |
|---|---|
| `e2e BLOCKED` exit 3 | The named app (`mtte2e.app` or `MinimAltTab Dev.app`) has no System & App Protection Override. Add it once (see Prerequisites). Do not grant the terminal. |
| `e2e INCONCLUSIVE` exit 5 | The owner or another app typed, clicked or scrolled during the run. Run again and keep still. Not a product bug. |
| `refusing to post keys: frontmost pid is ...` | Another app took focus. Run again without touching the Mac. |
| `run lock: held by ...` | Another script runs. Wait, or see the lock rules above. |
| `MinimAltTab pid N runs and was not started by this worktree` | Foreign instance. Ask the owner to quit it. |
| `refused: ...` exit 6 | The script runs from a copy of the tree. Run it from the main checkout or from a worktree that `scripts/worktree.sh` made. |
| `MinimAltTab (our binary) did not start within 30s` | Read the facts on the next line (binary, code signature, `Local.xcconfig`). `scripts/stop.sh` stops a late start. |
| `no 'evt=tap.created' log` | MinimAltTab has no permission, or the log is late. Check the app menu. |
| Option+Tab test inserts a tab | The hotkey does not swallow the key. This is a hotkey bug. Report the output. |
| Stuck Option key | Run `source scripts/lib.sh; run_e2e modifiers`. The helper releases keys itself; a crash is a helper bug. |
| Fixture left over | `scripts/fixture.sh quit` stops the fixture of this worktree by PID. |

## Docs check

`scripts/docs-check.sh` runs Vale on the lines that your change adds to `README.md`, `AGENTS.md` and `docs/**/*.md`. `check.sh` and the CI `lint` job run it. Old lines never block a change.

1. Each alert shows `file:line`, the rule, the text and a fix hint. Fix the sentence. Use short, active sentences of at most 25 words.
2. The rules are in `.vale/vale.ini`. The reasons for each rule are in `.vale/README.md`.
3. Text that must stay word for word (an owner quote, a command line, a list of file names) goes between `<!-- vale off -->` and `<!-- vale on -->`.
4. Do not use the markers on prose that an agent writes. A reviewer treats that as a finding.
5. `scripts/docs-check.sh --all` checks every tracked Markdown file. Use it to plan a clean-up.

## Compiler warning gate

`scripts/check.sh` fails on any compiler warning from our files (`minimalttab/`,
`mtte2e/`, `mttFixture/`, `minimalttabTests/`). Warnings from packages (Sparkle)
and Xcode tool noise do not count. `SWIFT_TREAT_WARNINGS_AS_ERRORS` alone is not
enough: Swift 6.4.4 keeps the group `SendableClosureCaptures` as a warning (see
`docs/GOTCHAS.md`).

- `check.sh` sets `MTT_XCB_RAW_LOG=build/xcodebuild-raw.log`. `xcb` (`lib.sh`)
  and `test.sh` append the raw `xcodebuild` output to it and still show the normal output.
- `scripts/warning-gate.sh build/xcodebuild-raw.log` reads that file after the build,
  the harness build, and the tests. Steps: `warning gate (build)`, `warning gate (test)`.
- A warning shows only when its file compiles. After you fix one, the next
  build recompiles the file. To see every warning, remove `build/` and run `check.sh`.
- Fix the cause of a warning. Do not add a suppression to pass the gate.
- Tests: `scripts/tests/warning-gate.test.sh`.

## CI

Required checks depend on the merge mode. See `docs/PLAN.md` "Merge modes".

**Decision: e2e runs in CI, as a separate job that is not required.**
`.github/workflows/e2e-spike.yml` starts only by hand (`gh workflow run
e2e-spike.yml`). The unit job `check` does not run e2e.

Evidence from the spike on image `xcode-27` (macOS 27.0.1, user `runner`,
launchd session `Aqua`, SIP off):

- The runner image grants Accessibility to `/bin/bash`, the runner agent, and
  `osascript` (`configure-tccdb-macos.sh` in `actions/runner-images`). So
  `mtte2e trusted` returns `true` with no extra step.
- The user TCC database does not exist on this image. The system database
  `/Library/Application Support/com.apple.TCC/TCC.db` takes a row for
  `io.github.helgeu.minimalttab.dev` (the Debug bundle ID) through `sudo sqlite3` (SIP is off). The
  ad-hoc signed Debug build (`MTT_ADHOC_SIGN=1`) then has permission. The
  event tap is created.
- CGEvent posting and the event tap work in the GUI session.
- Result of the runs with the grant: `smoke` pass, `hotkey` pass, `windows` fail (the cache
  bug of that day, fixed since; `windows` passes locally on 2026-12-30).
- Spike run 1 (no grant for the app): `smoke` pass, `hotkey` fail with
  `event tap stopped` (no permission): https://github.com/helgeu/minimalttab/actions/runs/52246808859
- Spike run 2 (system TCC row): `smoke` and `hotkey` pass:
  https://github.com/helgeu/minimalttab/actions/runs/52247532662
- Spike run 3 (same as run 2): same result:
  https://github.com/helgeu/minimalttab/actions/runs/52248702573

Rules for the CI job: keep it out of the required checks. The local key guard
is unchanged (the fixture is the frontmost app that it started). If Apple changes
the TCC schema or the image, the grant step can break; then the job fails and
the local run is the reference. Making it a push or PR job is a follow-up
(`mtt-ale.14`); do it only after `windows` passes.


## Checklist: mtt-zp3.2, mtt-zp3.139 (Accessibility permission)

Pane name `<pane>`: Accessibility (macOS 14 to 26), Device Control and Data Access
(27.0 to 27.2), System & App Protection Override (27.3 and later).

Setup: run `scripts/reset-permissions.sh`.

1. Start the app with `scripts/run.sh`.
2. A macOS prompt appears. It asks for permission.
3. Click the menu bar icon. The menu shows `<pane>: Not allowed` and
   `Open <pane> Settings…`.
4. Click `Open <pane> Settings…`. System Settings opens at Privacy & Security.
   On 27.3 and later an alert also lists the steps (click `<pane>`, +, choose
   MinimAltTab, Override System Protections, OK on each warning, Allow System & App Protection
   Override). Check that the alert is in front of System Settings and that the
   button names match the sheet. Tell us if it opens the wrong page.
5. Allow MinimAltTab in `<pane>`.
6. Wait a few seconds. Open the menu again. It shows `<pane>: Allowed`. The
   open-settings item is gone. You did not restart the app.
7. Run `scripts/run.sh` again (rebuild). The menu still shows `Allowed`.
   No new prompt appears.
8. Revoke: in System Settings, remove or switch off MinimAltTab in `<pane>`.
   Wait 5 seconds (the poll interval while allowed).
9. Open the menu. It shows `<pane>: Not allowed` and `Open <pane> Settings…`.
   Option+Tab does nothing. To see the in-place change, open the menu before
   the 5 seconds of step 8 end and keep it open: the same menu changes its items.
10. Re-grant: allow MinimAltTab in `<pane>` again. Wait 2 seconds (the poll
    interval while not allowed). The menu shows `<pane>: Allowed`, the
    open-settings item is gone, and Option+Tab works. You did not restart the app.

## When must I allow MinimAltTab again?

| When | Allow again? | Why |
|---|---|---|
| Normal rebuilds | No | macOS ties the permission to the bundle ID and the signing certificate. Both stay the same. |
| After a rename of the app bundle | Usually no | Same bundle ID and certificate. The Settings list can show the old name for a while. If the menu says "Not allowed", allow it again. |
| During a first-start test | Yes, on purpose | `scripts/reset-permissions.sh` clears the permission so you can test the first-start request. |
| First install of a released version | Yes, once | Releases use the Developer ID certificate. macOS treats it as a different signer. |
| macOS 27.3 update | No | Earlier grants stay valid (https://developer.apple.com/news/?id=oqng0zjk). Check that the menu shows `System & App Protection Override: Allowed`. |

## Checklist: mtt-zp3.4 (window cache)

Setup: start a Debug build with `scripts/run.sh`. Open some windows on the
current Space. Keep one minimized and one app hidden for the steps below.

1. Click the menu bar icon. Open the submenu `Debug: Windows (N)`.
2. Compare the list with your real windows on the current Space. Each line is
   `App — title`. Tell us about missing or extra windows. Windows on other
   Spaces show too. This is intended (see `docs/PLAN.md`).
3. Minimize a window. Open the menu again. The line shows `[min]`.
4. Restore it. `[min]` is gone.
5. Hide an app with Cmd+H. Its lines show `[hidden]`. Show it again. The tag goes.
6. Close a window. Its line is gone. No ghost lines stay.
7. Open a new window. It appears in the list.
8. Change a title (for example, open a new Safari tab). The line updates.
9. Quit an app. All its lines go. Start an app. Its windows appear.
10. With about 20 windows open, the menu still opens fast.

## Checklist: mtt-zp3.3 (Hotkey: event tap and switcher steps)

Setup: run `scripts/run.sh`. In a second terminal, run `scripts/logs.sh`.
The log shows `evt=tap.created` after the start. Each effect below shows as
`evt=hotkey.effect kind=<kind> step=<n>` (for example `kind=show step=1`;
`hide` has no step). The switcher panel shows too, and the log shows what the
hotkey did. Open TextEdit with an empty document.

1. Press Option+Tab. No tab character appears in TextEdit. The log shows
   `show step=1`, then (after you release Option) `commit step=1` and `hide`.
2. Hold Option. Press Tab 3 times. Press Shift+Tab once. Release Option.
   The log shows `show step=1`, `select step=2`, `select step=3`,
   `select step=2`, `commit step=2`, `hide`.
3. Hold Option. Press Shift+Tab. The log shows `show step=-1`. Release Option.
   The log shows `commit step=-1`.
4. Hold Option and keep Tab down. The log shows more `select` lines (repeat).
5. Press Option+e, then e. TextEdit types `é`. The log shows nothing.
6. Press Command+Tab. The macOS app switcher opens as usual. The log shows nothing.
7. Press Tab alone. TextEdit types a tab. The log shows nothing.
8. Press Control+Option+Tab. TextEdit is not blocked by the app. The log shows nothing.
9. Hold Option. Press Tab once. While you hold Option, press Command (then repeat with Control). The log
   shows `show step=1`, then `hide` (reset, no commit). Release both keys.
   Press Option+Tab again. The log shows `show step=1` (not `select`).

## Signed appcast (release run)

`release.yml` runs `scripts/release-notes.sh` and `scripts/appcast.sh` after the dmg step. The secret
`SPARKLE_ED_PRIVATE_KEY` reaches `generate_appcast` only on stdin. Script tests use stub tools and a fake key:
`scripts/tests/appcast.test.sh`, `release-notes.test.sh`, `publish.test.sh`.

Release text: to write a friendly note, commit `docs/release-notes/X.Y.Z.md` before the run (X.Y.Z is the
GitVersion version). `release-notes.sh` copies it, the appcast embeds it, and `publish.sh` uses the same
committed file for the GitHub release. Without the file, the notes come from the commit subjects and the
release page from `--generate-notes`. The feed is signed, so write the file before the run. A real release
run must prove:

1. The artifact holds `appcast.xml` and `MinimAltTab-X.Y.Z.md`.
2. The run log shows no key, signing identity, or team ID.
3. `scripts/publish.sh --run <id> --dry-run` accepts the appcast.
4. `sign_update --verify appcast.xml` accepts the feed (key from the owner's keychain).

## Homebrew cask: bump after a release

The cask is in the repo `helgeu/homebrew-tap`, file `Casks/minimalttab.rb`. Do this after each
GitHub release:

1. Read the new sha256 from the `MinimAltTab-X.Y.Z.dmg.sha256` release asset.
2. In the tap, set `version "X.Y.Z"` and the new `sha256`. Keep the `url` line unchanged.
3. Run `brew fetch --cask helgeu/tap/minimalttab`. It checks the sha256.
4. Commit with `chore(cask): bump minimalttab to X.Y.Z` and push to `main`.

`brew livecheck --cask helgeu/tap/minimalttab` shows when a newer release exists.

The cask has `auto_updates true` (after `livecheck`, as the Homebrew Cask Cookbook orders the
stanzas). What `brew upgrade` does depends on the Homebrew version (docs.brew.sh FAQ, "How does brew upgrade
handle apps that update themselves?", read 2027-01-01; brew source `env_config.rb` at tags 5.1.12 and 6.0.0):

- Homebrew 6.0.0 (2026-06-11) and later: a plain `brew upgrade` includes the cask when the installed app is older than
  the cask, and skips it when the app is the same version or newer.
  `HOMEBREW_NO_UPGRADE_AUTO_UPDATES_CASKS=1` turns this off.
- Homebrew before 6.0.0: the cask is skipped unless `--greedy` (5.1.x had an opt-in, `HOMEBREW_UPGRADE_AUTO_UPDATES_CASKS=1`).
- Every version: `--greedy` includes the cask (manual: `--greedy` "Also include outdated casks with version :latest and
  auto_updates true casks that would otherwise be skipped").

Not measured on this Mac: `brew` here reports no real version (`Homebrew >=4.3.0 (shallow or no git repository)`), and the
tap is not installed. A bump of `version` and `sha256` is still needed after each release: `brew install` reads the
cask, not the appcast.

## Sparkle version watch

`.github/workflows/sparkle-watch.yml` runs every Monday (and by hand with `gh workflow run sparkle-watch.yml`).
It runs `scripts/sparkle-watch.sh`: the script compares the `# version` comment on the `revision` line of Sparkle in `project.yml` with
the latest Sparkle release. If the release is newer, it opens one issue "Sparkle X.Y.Z available" (or
updates the open one). Test it without a write call: `scripts/sparkle-watch.sh --dry-run`. The unit
tests are `scripts/tests/sparkle-watch.test.sh` (stub `gh`). `SPARKLE_WATCH_LIVE=1 scripts/tests/sparkle-watch.test.sh` also checks the `gh issue list` author filter against the real `gh` (network, read only).
