# Plan: demo list mode (mtt-ale.31)

The live panel shows private window titles. The owner does not publish those.
A demo list mode feeds the panel a fixed list of demo windows. README and
release images then show the same clean panel every time.

Owner defaults (2026-12-31): Debug build only, behind the launch flag
`--demo-windows`. A fixed list of demo windows. The screenshot scenario can use
it.

## Design

### Where the demo list enters

`AppDelegate` builds `SwitcherController` with two inputs that matter here:

- `windows: () -> [WindowInfo]`: today it reads
  `windowCache.cache.orderedWindows`.
- `focuser: WindowFocusing`: today `ObservedFocuser` over the real focuser.

This is the smallest seam. Under `#if DEBUG`, when
`CommandLine.arguments` contains `--demo-windows`, `AppDelegate` gives:

- `windows: { DemoWindows.list }`
- `focuser: NoFocus()`: a `WindowFocusing` that does nothing.

The window cache, the app workers, the hotkey tap and the switcher state
machine stay the same. The cache still runs; the panel does not read it.
Selecting a demo row and releasing Option closes the panel (the normal commit
path) and focuses nothing.

### Demo data (Core)

New file `minimalttab/Core/DemoWindows.swift`, inside `#if DEBUG`:

- `enum DemoWindows { static let list: [WindowInfo] }`, in MRU order.
- Entries (app, bundle ID, title):
  1. Safari, `com.apple.Safari`, "Apple Developer"
  2. Mail, `com.apple.mail`, "Inbox"
  3. Notes, `com.apple.Notes`, "Shopping list"
  4. Terminal, `com.apple.Terminal`, "~ — zsh"
  5. Calendar, `com.apple.iCal`, "Calendar"
  6. Finder, `com.apple.finder`, "Downloads"
- `id` 1...n, `pid` 0 (no real process), `role` `AXWindow`, `subrole`
  `AXStandardWindow`, not minimized, app not hidden. Optional: one minimized
  entry, to show the minimized style.
- `static func isActive(_ arguments: [String]) -> Bool` returns true when the
  flag is present. Pure, so tests cover it.

### Icons for apps that may not run

`SwitcherPanel` today takes the icon from
`NSRunningApplication(processIdentifier: row.pid)?.icon`. Demo rows have no
process. Change:

- `PanelRow` gets `bundleID: String?` (copied from `WindowInfo` in
  `SwitcherList.model`).
- Icon order: the running app by pid; else
  `NSWorkspace.shared.urlForApplication(withBundleIdentifier:)` and
  `NSWorkspace.shared.icon(forFile:)`; else an SF Symbol
  (`NSImage(systemSymbolName: "macwindow", accessibilityDescription: nil)`).
- Sources: Apple documentation for `NSWorkspace` and `NSImage` only
  (clean-room). All listed apps ship with macOS, so the icons are present.

This change also helps real rows when a process quits while the panel shows.

### Release cannot enable it

- `DemoWindows`, `NoFocus` and the flag check are inside `#if DEBUG`. The
  Release build has no code that reads `--demo-windows`.
- Proof: `scripts/verify-release.sh` checks that the Release binary has no
  string `--demo-windows` (`strings` or `grep -c` on the Mach-O). A script test
  feeds it a fake binary with and without the string.

## Steps

Each step is one bead, one branch, one PR. Order: 1, 2, 3, then 4.
Beads: step 1 `mtt-ale.31.1`, step 2 `mtt-ale.31.2`, step 3 `mtt-ale.31.4`,
step 4 `mtt-ale.31.3` (also blocked by `mtt-zp3.53.5`).

| # | Bead title | Files | Tests |
|---|---|---|---|
| 1 | Demo list data and flag parse in Core | `Core/DemoWindows.swift`, `minimalttabTests/DemoWindowsTests.swift` | list order, unique ids, all switchable by `WindowRules.isSwitchable`, generic titles, `isActive` true/false |
| 2 | Panel icon by bundle ID when no process runs | `Core/SwitcherPanelModel.swift` (`PanelRow.bundleID`), `Core/Switcher.swift` (model copy), `Shell/UI/SwitcherPanel.swift` | `SwitcherList.model` copies `bundleID`; existing panel tests |
| 3 | `--demo-windows` seam in AppDelegate and Release guard | `App/AppDelegate.swift`, new `NoFocus` (Debug), `scripts/verify-release.sh`, `scripts/tests/` | unit test: `NoFocus` focuses nothing; script test for the strings check |
| 4 | Screenshot scenario option `MTT_SHOT_DEMO=1` | `scripts/e2e.sh`, `docs/TESTING.md` | e2e `screenshot` with `MTT_SHOT_DEMO=1` writes a PNG; key sequence expects the front pid to stay the same |

Step 4 starts the app with `--demo-windows`, starts no fixtures, and keeps
`--expect-front-pid` at the current front app, because commit focuses nothing.

## Collision risk

- `scripts/e2e.sh` and `docs/TESTING.md`: busy with mtt-zp3.53.5. Step 4 goes
  last and starts after that PR merges.
- `App/AppDelegate.swift`: telemetry PRs #151 and #152 may touch it. Step 3
  rebases on `main` before review.
- `Core/Switcher.swift`, `SwitcherPanel.swift`: no open PR touches them now.
