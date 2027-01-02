# Observability

Status: approved. Steps 1 and 2 are merged (`332edae`, PR #71). Issue: `mtt-zp3.110`.

Observability: the owner can see from the outside what the app did and why.
This spec uses only Apple built-in tools. All data stays on the Mac.

## Goal

The design must answer three owner questions:

| # | Question | Signal | Where the owner looks |
|---|---|---|---|
| Q1 | Why did the switcher miss windows at 14:02? | Logs, one `switch` interval | Console.app or `log show` |
| Q2 | How long does Option+Tab take to show the panel (p50/p95)? | `switch` intervals | Instruments, Copy diagnostics |
| Q3 | How often does macOS disable the event tap? | `tap.disabled` events | Copy diagnostics, `log show` |

## Terms

- **Signal:** one kind of telemetry data. This spec uses three: logs, metrics,
  and traces.
- **Interval:** a trace span; a named time range with a begin and an end.
  Apple calls it a signposted interval.
- **Decorator:** a wrapper with the same interface as the adapter it wraps. It
  records telemetry and then calls the real adapter.
- **Sink:** the object that writes telemetry to the system.
- **Fold:** a pure function that turns a list of records into one summary value.

## Design

### Signals

| Signal | Apple API | Content |
|---|---|---|
| Logs | `os.Logger` | One structured line per event (catalogue below) |
| Traces | `OSSignposter` | `switch` interval and its children |
| Metrics | none at run time | A pure fold over the log store, on request |
| Export | `OSLogStore(scope: .currentProcessIdentifier)` | Copy diagnostics menu item |

The app keeps no counter state at run time. The unified log is the single
source of truth. Metrics are a view of it.

### Where the types live

`docs/ARCHITECTURE.md` says: Core imports Foundation only, holds no globals,
and does no I/O. Protocols mark the core/shell seams. Effects are data.

- **Core** holds the values and the pure functions:
  - `TelemetryEvent`: an `enum` with one case per catalogue entry.
  - `IntervalName`: an `enum` with the signpost names.
  - `TelemetryRecord`: date, category, kind (event, interval begin,
    interval end), name, fields.
  - `TelemetryRecord.parse(message:)` and `TelemetryEvent.message`: the
    one line format, in both directions.
  - `DiagnosticsSummary.fold(_:)` and `OpenMetrics.render(_:)`.
- **Shell** holds the effects:
  - `TelemetrySink`: a `struct` of two closures (`event`, `interval`).
    This is the neutral interface. A count is an event; the fold counts it.
  - `TelemetrySink.osLog`: the live sink. It owns the `Logger` and
    `OSSignposter` values. It is the only file that imports `os` for telemetry.
    It logs the pre-built line as `logger.log(level: e.level,
    "\(e.message, privacy: .public)")`. Without `.public`, `log show` shows
    `<private>` for the whole line outside a debugger.
  - `LogStoreReader`: reads `OSLogStore` and returns `[TelemetryRecord]`.
  - The decorators, one per adapter.
- **Tests** hold `TelemetrySink.recording(into:)`, a sink that appends to arrays
  (`minimalttabTests/TelemetrySinkRecording.swift`).

Reason: the event values and the fold are pure and need unit tests, so they
belong in Core. Writing to the log is I/O, so the sink belongs in Shell.
Core never calls the sink. Core code stays free of telemetry calls.

```swift
// Shell/Telemetry/TelemetrySink.swift
struct TelemetrySink: Sendable {
  var event: @Sendable (TelemetryEvent) -> Void
  var interval: @Sendable (IntervalName) -> IntervalHandle
}
```

Decision (2026-12-29): the interface has two closures. The earlier `count`
closure wrote the same line as `event`, so it is removed.

### Privacy by type

`TelemetryEvent` cases carry only these field types. None of them holds free
text:

| Type | Content | Built from |
|---|---|---|
| `Pid` | `Int32` | process id |
| `Count`, `Milliseconds`, `Attempt` | `Int` | numbers |
| `AXCode` | `Int32` | `AXError.rawValue` |
| `AppName` | app display name | `AppName(_ app: RunningAppRecord)` only |
| `TapDisabledReason`, `SwitchOutcome`, `AXNotificationName` | `enum` | fixed cases |
| `AppVersion` | version numbers (`Int` parts) | `Bundle.main`, `ProcessInfo.operatingSystemVersion` |
| `[PidCount]`, `[Pid]` | lists of the above | |

Rules:

- No case of `TelemetryEvent` has a `String` or `Substring` associated value.
- `AppName` has no `init(String)`. Its only initializer takes the running-app
  record (from `NSRunningApplication`). A window title is a `String` on
  `WindowInfo`, so it has no path into an event.
- `login.item.failed` carries `ErrorCode` (domain enum plus code), not
  `localizedDescription`.

Tests that prove it:

1. A Core test walks one sample value of every `TelemetryEvent` case with
   `Mirror`, recursively, and fails if any child is a `String` or
   `Substring`. A `CaseIterable` sample list keeps the test complete: a
   switch over the cases without `default` fails to compile when a case is
   added.
2. A decorator test runs the window-read decorator on a fake adapter whose
   windows have the title `TITLE-CANARY-7f3a`. It checks that no recorded
   `message` contains the canary.
3. Issue 3 adds the same canary check to the Copy Diagnostics text.

Owner decision (2026-12-29): app names are public in logs. Window titles stay
private. Owner decision (2027-01-01, security spike S-4): Copy Diagnostics has
no app names, because an app name can show something private (an employer tool,
a VPN or health app) and the report is meant for a public issue. The local log
keeps the names. A preview sheet with an "Include app names" switch, off by
default, is planned in `mtt-ale.20`.

### Decorator placement

The composition root (`App/AppDelegate.swift`) builds each adapter, wraps it
in its decorator, and passes the wrapped value on. Only decorators and the
composition root see `TelemetrySink`.

```swift
// App/AppDelegate.swift (composition root)
let sink = TelemetrySink.osLog
let windowCache = WindowCacheStore(observer: WindowCacheObserver.silent.observed(by: sink))
let hotkey = HotkeyTap(report: HotkeyObserver.report(by: sink))
```

| Adapter | Decorator records |
|---|---|
| AX window read (`AppWorker`) | `ax.read`, `ax.read.failed`, `ax.role.failed`, `ax.attr.failed`, `ax.subscribe.failed`, `ax.unresponsive`, `ax.responsive`, `ax.notified`, `focus.unminimize`, interval `ax.read` |
| Window cache (`WindowCacheStore`) | `cache.started`, `cache.seeded`, `app.launched`, `app.terminated`; `debug` lines `cache.change`, `focus.observed` |
| Hotkey tap (`HotkeyTap`) | `hotkey.effect`, `tap.created`, `tap.failed`, `tap.disabled`, `tap.stopped`, interval `switch` begin |
| Switcher panel (`SwitcherController`) | `cache.snapshot`, `panel.shown` (issue 1); intervals `list`, `render`, `switch` end (issue 2) |
| Focus (`WindowFocuser`) | `focus`, `focus.target.gone` |
| Permission, login item | `permission.changed`, `settings.open.failed`, `login.item.failed` |
| Updater (`Updater`) | `update.disabled`, `update.check`, `update.found`, `update.none`, `update.failed` |
| Status item (`AppDelegate`) | `status.icon.fallback` |

Some adapters are classes with callbacks. Two patterns are allowed. If the
adapter has a protocol or closure port, wrap the port. If the adapter calls
back into the app, wrap the callback closure that the composition root passes
in. The implementer picks one per adapter and records it in the PR.

### Line format

One line per event: `evt=<name> key=value key=value`. Keys are lower case,
values have no spaces. `TelemetryEvent.message` writes it, and
`TelemetryRecord.parse` reads it. A unit test checks the round trip.

Subsystem: `io.github.helgeu.minimalttab`. Category: the first part of the
event name (`ax`, `cache`, `tap`, `panel`, `focus`, `app`).

## Event catalogue

Privacy: pids, counts, codes, and durations are public. App names are public
in the local log (the owner needs them for Q1) but never go into Copy
Diagnostics: the report drops the `app` field. Window titles are private and
never go into either.

| Event | Level | Fields | Meaning |
|---|---|---|---|
| `app.started` | notice | `version`, `build`, `macos` | App launch |
| `cache.started` | notice | `apps` | Window cache start |
| `cache.snapshot` | notice | `total`, `apps`, `per_app` (`pid:count` list), `untracked` (pid list) | Cache content when the panel opens (Q1). `untracked` lists running regular apps (activation policy `.regular`) with zero cached windows or no cache entry |
| `cache.gap` | debug | `gaps` (`pid:windowServer/cached` list) | Only when the panel opens and an app with a cache entry has more layer 0 windows (at least 50x50) in CoreGraphics, on any Space, than cached windows. A hint, not proof: browser pop-ups, duplicates of minimized windows and ghost windows count too, so many apps with one window show a gap. It also flags ghost off-screen windows. Read it as a hint. It shows apps whose AX window list omits windows of other Spaces or of a full-screen Space (mtt-zp3.154, mtt-zp3.121) |
| `app.launched` | notice | `pid`, `app` | Workspace launch event |
| `app.terminated` | notice | `pid`, `total` | Workspace terminate event |
| `ax.read` | notice | `pid`, `app`, `windows`, `ms` | One AX window read finished |
| `ax.read.failed` | notice | `pid`, `app`, `code`, `attempt` | AX read returned an error |
| `ax.role.failed` | notice | `pid`, `app`, `window`, `code`, `count` | The role read of one window failed while the window list read worked. The first failure of a window logs at once. Later ones log at most once per minute; `count` is the number of failures since the last line. The worker keeps the last good role, or holds a new window back and reads again (mtt-zp3.77) |
| `ax.attr.failed` | notice | `pid`, `app`, `window`, `attr`, `code`, `count` | The title, minimized or subrole read of one window failed with a transient error while the window list read worked. `attr` is `title`, `minimized` or `subrole`. The log never carries the value. The first failure of a window and attribute logs at once. Later ones log at most once per minute; `count` is the number of failures since the last line. The worker keeps the last good value and reads again (mtt-jar.3) |
| `ax.subscribe.failed` | notice | `pid`, `notification`, `code` | AXObserver subscribe failed |
| `ax.unresponsive` | notice | `pid`, `code` | AX timeout for an app |
| `ax.responsive` | notice | `pid` | App answers AX again |
| `ax.notified` | debug | `pid`, `notification` | An AX notification arrived from an app. Each one but `focused_window_changed` starts a window list read after a 100 ms debounce, so the line names the event that started the refresh, for example after a window is hidden with `orderOut` (mtt-jar.15). Read it with `log show --debug` |
| `tap.created` | notice | none | Event tap installed |
| `tap.failed` | error | none | Event tap creation failed |
| `tap.disabled` | error | `reason` (`timeout`, `user_input`) | macOS disabled the tap (Q3) |
| `tap.stopped` | notice | none | Event tap removed |
| `update.disabled` | notice | `reason` (`debug_build`, `no_feed`, `no_key`) | The updater did not start at launch (`UpdatePolicy`) |
| `update.check` | notice | none | Sparkle loaded an appcast (the updater asked the feed) |
| `update.found` | notice | `version` | The feed has a valid newer update. `version` is the display version of the entry |
| `update.none` | notice | none | The feed has no newer update |
| `update.failed` | error | `code` (`ErrorCode`) | A check ended with an error (no feed, bad signature, network). A check with no update is `update.none`, never `update.failed` |
| `status.icon.fallback` | error | none | The dog face image failed to load; the item shows the system symbol |
| `hotkey.effect` | notice | `kind` (`show`, `select`, `commit`, `hide`), `step` (not for `hide`) | The tap sent one effect to the switcher |
| `switch.end` | notice | `outcome` (`shown`, `cancelled`, `superseded`), `ms` | The `switch` interval ended. `ms` runs from the Option+Tab key-down to the end. Q2 uses only `outcome=shown`. `OSLogStore` returns no signposts, so the fold reads this line |
| `panel.shown` | notice | `raw`, `listed`, `step`, `visible` | Panel visible. `raw`: windows in the cache. `listed`: rows after the Core filter (Q1); with "Show apps without windows" on, it can be larger than `raw` (app rows). `visible`: rows drawn; the rest show as "↑/↓ N more" |
| `focus` | notice | `pid`, `steps` | Focus plan run |
| `focus.target.gone` | notice | `pid` | Window closed before focus |
| `focus.unminimize` | debug | `pid`, `subscribed` (`true`, `false`), `outcome` (`done`, `timed_out`), `ms` | The wait for an un-minimized window ended. `subscribed=false`: the app gave no deminiaturize subscription (Finder, AX error -25207), so the wait read the state in 50 ms slices. `ms` is the wait after the un-minimize call (mtt-jar.13). Read it with `log show --debug` |
| `permission.changed` | notice | `allowed` | Permission state change |
| `settings.open.failed` | error | none | System Settings did not open |
| `login.item.failed` | error | `code` (`ErrorCode`) | SMAppService change failed |
| `space.changed` | notice | `apps` | Active Space changed. Every app worker reads its window list again (`apps`: worker count). No titles. The app activation also reads the activated app again (mtt-bom.4) |
| `hidden.scan` | notice | `pids`, `windows`, `ms` | One pass that looked for windows that no public window list gave (mtt-bom.15). `pids`: apps that scanned, `windows`: windows found, `ms`: time of the whole pass. Logged only when an app scanned. Triggers: app start or launch, active Space change, app activation; one pass per 400 ms. No titles |
| `hidden.focus` | notice | `pid`, `outcome` (`focused`, `gave_up`), `attempt` | End of the focus of a window that only the private call gave (second stage, up to 3 attempts, mtt-bom.15) |
| `cache.seeded` | notice | `on_screen`, `numbers` (`available`, `missing`) | Start-up order seeded once |

`debug` lines (per-change cache updates) have the names `cache.change` (`total`)
and `focus.observed` (`pid`). The fold ignores them. `app.launched` and
`app.terminated` are `notice`, not `info`: macOS does not keep `info` lines on
disk, so the start-up launches were missing from `log show` (`mtt-zp3.110.4`).

## Signposts

Subsystem as above, category `PointsOfInterest`, so that Instruments shows
them in the Points of Interest track.

| Interval | Begin | End | Parent |
|---|---|---|---|
| `switch` | Option+Tab key-down in the tap | Panel visible (`panel.shown`) | none |
| `list` | Start of the ordered list build | List ready | `switch` |
| `render` | Start of panel layout | Panel visible | `switch` |
| `ax.read` | AX read for one app starts | Read ends | none |

`list` and `render` have no explicit parent ID. Instruments nests them under
`switch` by time only: they begin and end inside the open `switch` interval.

Note: the switcher builds the list from the window cache, not from a live AX
read. So the child of `switch` is `list`, not `ax.list`. AX reads have their
own `ax.read` interval.

If the user releases Option before the panel shows, the `switch` interval
ends with the outcome `cancelled`. The fold excludes these from Q2.

Owner decision (2026-12-29): the child interval is named `list`.

### How the `switch` handle passes between decorators

The composition root owns one `SwitchTrace` value holder: a `@MainActor
final class` with one property, `current: IntervalHandle?`. It is an
instance, not a global. The root passes the same instance to the hotkey
decorator and to the panel decorator.

- Hotkey decorator, on `.show`: if `current` is set, end it with the outcome
  `superseded`. Then begin a new `switch` interval and store it.
- Panel decorator, on panel visible: end `current` with the outcome `shown`,
  then set `current = nil`.
- Hotkey decorator, on `.hide` or `.commit` while `current` is set: end it
  with the outcome `cancelled`, then set `current = nil`.

All three run on the main actor, so the holder needs no lock. The fold uses
only the outcome `shown` for Q2.

The end signpost of the os sink (`TelemetrySink.osLog`) carries only the bare
outcome as its message (`shown`, `cancelled`, `superseded`, or `none` for an
interval with no outcome), never `outcome=shown`. The `outcome=<o>` text exists
only in the `evt=switch.end` line, which `SwitchTrace` writes when it ends the
interval.

## The pure fold

```swift
// Core/Telemetry/DiagnosticsSummary.swift
struct DiagnosticsSummary: Equatable {
  var counts: [CounterKey: Int]
  var switchDurations: [Duration]
  var axReadDurations: [Duration]
  var window: ClosedRange<Date>
}
extension DiagnosticsSummary {
  static func fold(_ records: [TelemetryRecord]) -> DiagnosticsSummary
}
func percentile(_ p: Double, of sorted: [Duration]) -> Duration?
```

- **Input:** `[TelemetryRecord]` from `LogStoreReader`, in date order.
- **Intervals:** pair a begin and an end by signpost ID. Drop a begin with no
  end. Drop an end with no begin.
- **Percentile method:** nearest rank. Sort the samples (`count` = n). Rank
  `r = Int((p * Double(n) - 1e-9).rounded(.up))`, then clamp `r` to `1...n`.
  Return element `r - 1`. Return `nil` for no samples. The `1e-9` guard keeps
  `0.95 * 20` (stored as 19.000000000000004 or 18.999…) at rank 19.
- **Output:** `OpenMetrics.render(summary) -> String`, ending with `# EOF`.
  Each summary prints `_count` next to the quantiles, so the reader sees n.

OpenMetrics families. The `# TYPE` line uses the family name. Counter
samples add `_total`. Only `_seconds` families have a `# UNIT` line.

| Family (`# TYPE`) | Sample names | Type | `# UNIT` | Labels |
|---|---|---|---|---|
| `minimalttab_switch_panel_seconds` | same, `_count`, `_sum` | summary | `seconds` | `quantile` = `0.5`, `0.95` |
| `minimalttab_ax_read_seconds` | same, `_count`, `_sum` | summary | `seconds` | `quantile` = `0.5`, `0.95` |
| `minimalttab_event_tap_disabled` | `…_total` | counter | none | `reason` |
| `minimalttab_ax_read_failures` | `…_total` | counter | none | `code` |
| `minimalttab_ax_subscribe_failures` | `…_total` | counter | none | `code` |
| `minimalttab_ax_unresponsive` | `…_total` | counter | none | none |
| `minimalttab_panel_shown` | `…_total` | counter | none | none |

Example:

```text
# TYPE minimalttab_event_tap_disabled counter
minimalttab_event_tap_disabled_total{reason="timeout"} 2
# TYPE minimalttab_switch_panel_seconds summary
# UNIT minimalttab_switch_panel_seconds seconds
minimalttab_switch_panel_seconds{quantile="0.5"} 0.041
minimalttab_switch_panel_seconds{quantile="0.95"} 0.118
minimalttab_switch_panel_seconds_count 20
minimalttab_switch_panel_seconds_sum 1.02
# EOF
```

The window covers the records read (current process, see limits below).

## Copy diagnostics

A status menu item "Copy Diagnostics". It puts plain text on the clipboard.

Content, in this order:

1. Header: app version, build, macOS version, process uptime, permission
   state, event tap state.
2. The OpenMetrics text from the fold.
3. The last 15 minutes of this process's `notice` and higher lines.

Limits:

- At most 2000 log lines and 256 KB. Cut the oldest lines first and add one
  line `truncated=<n>`.
- No window titles and no app names. Private fields stay redacted. The report
  drops the `app` field of every line; it keeps `pid`.
- The metrics are folded from the same sanitized lines as the log part, so a
  label value (`reason`, `code`) that does not fit its field shows as
  `<redacted>`. The header `event_tap` is `active` or `inactive`; any other
  value shows as `<redacted>`.
- The text is meant to be safe to paste into a public issue. The clipboard is
  readable by other apps, so the report holds only numbers, counts, codes,
  durations and fixed words.
- The read runs off the main actor. The menu item shows "Copying…" until done.

Owner decision (2026-12-29): the limits are 15 minutes, 2000 lines, 256 KB.

`OSLogStore(scope: .currentProcessIdentifier)` reads only the current
process run. For older data, the owner runs:

```sh
log show --predicate 'subsystem == "io.github.helgeu.minimalttab"' \
  --start "2026-12-29 14:01:00" --end "2026-12-29 14:03:00" --info
```

For full system context: `sudo log collect --last 10m`.

## How the owner answers the questions

- **Q1:** open Console.app, filter subsystem `io.github.helgeu.minimalttab`,
  go to 14:02. Find `panel.shown` and the `cache.snapshot` just before it.
  Then decide:
  - Missing pid in `untracked`, or absent from `per_app`: the cache never
    tracked the app or its windows. Look for `app.launched`,
    `ax.read.failed`, `ax.subscribe.failed`, or `ax.unresponsive` for that
    pid.
  - Pid in `per_app` with the right count, but `listed` < `raw` in
    `panel.shown`: the Core filter dropped the window (with "Show apps without
    windows" on, `listed` can exceed `raw`; count only window rows).
- **Q2:** Copy Diagnostics gives `minimalttab_switch_panel_seconds` p50 and
  p95. For one slow switch, record with Instruments (Points of Interest) and
  read the `list` and `render` children.
- **Q3:** Copy Diagnostics gives `minimalttab_event_tap_disabled_total` by
  reason. For a time range, use `log show` with `evt=tap.disabled`.

## What changes in existing code

The decorators replace all direct `Logger` use. These seven instances go
away:

- `minimalttab/App/AppDelegate.swift`
- `minimalttab/Shell/Focus/WindowFocuser.swift`
- `minimalttab/Shell/Hotkey/HotkeyTap.swift`
- `minimalttab/Shell/System/LoginItemService.swift`
- `minimalttab/Shell/System/PermissionMonitor.swift`
- `minimalttab/Shell/Windows/AppWorker.swift`
- `minimalttab/Shell/Windows/WindowCacheStore.swift`

`docs/ARCHITECTURE.md` changes its logging rule to: "Record telemetry only in
decorators built at the composition root. See `docs/OBSERVABILITY.md`." A
guard in `scripts/check-guards.sh` fails if `Logger(` or `OSSignposter(`
appears outside `Shell/Telemetry/`.

## Testing

- **Unit (Core):** line format round trip; fold counts; interval pairing with
  missing begin or end; nearest-rank percentile with 0, 1, 2, 20 samples
  (p95 of 20 samples is element 19), and p = 0 and p = 1 (clamp);
  OpenMetrics output against a fixed text; the `Mirror` privacy test.
- **Decorator (Shell):** each decorator with `TelemetrySink.recording` and a
  fake adapter. Check the events and their order, and that the decorator
  returns the adapter result unchanged. The window-read decorator test also
  runs the title canary check. A `SwitchTrace` test checks `shown`,
  `cancelled`, and `superseded`.
- **E2E:** one check in `scripts/e2e.sh`. Open the panel once with the
  fixture, then read this process's log with `log show` and find `panel.shown`
  and a `switch` interval end. A Debug-only `--dump-diagnostics` flag prints
  the Copy Diagnostics text, so e2e can check it without the clipboard.

## Implementation order

1. `mtt-zp3.110.1`: sink, line format, privacy types, window-read and cache
   decorators, and a minimal panel decorator. The panel decorator wraps the
   panel-shown callback that the composition root passes to
   `SwitcherController`. It logs `cache.snapshot` and `panel.shown` (`raw`,
   `listed`). This makes the missing-windows bug `mtt-zp3.77` diagnosable
   first.
2. `mtt-zp3.110.2`: hotkey, focus, and system decorators, `SwitchTrace`, the
   `switch`, `list`, and `render` signposts, guard, `ARCHITECTURE.md` rule.
3. `mtt-zp3.110.3`: fold, OpenMetrics text, Copy Diagnostics.

## Research summary

Options compared: Apple built-in (chosen), Apple plus swift-metrics and
Prometheus text, OpenTelemetry Swift with a local collector, signposts only.
The owner chose Apple built-in for no dependencies, no extra processes, and no
run-time metrics state.

Sources:

- Unified logging: "This system centralizes the storage of log data in memory
  and on disk, rather than writing that data to a text-based log file."
  <https://developer.apple.com/documentation/os/logging>
- Logger in Swift:
  <https://developer.apple.com/documentation/os/generating-log-messages-from-your-code>
- Viewing logs (Console, `log`, Instruments):
  <https://developer.apple.com/documentation/os/viewing-log-messages>
- OSSignposter: "Signposts allow you to record meaningful information about
  the duration of your app's tasks using the same subsystems and categories
  that you use for logging."
  <https://developer.apple.com/documentation/os/ossignposter>
- OSLogStore: <https://developer.apple.com/documentation/oslog/oslogstore>
- `OSLogStore.Scope.currentProcessIdentifier`, macOS 12.0 and later
  (verified; our target is macOS 14):
  <https://developer.apple.com/documentation/oslog/oslogstore/scope/currentprocessidentifier>
- `OSLogStore.local()` needs an admin account and the
  `com.apple.logging.local-store` entitlement, so the app uses the
  current-process scope only:
  <https://developer.apple.com/documentation/oslog/oslogstore/local()>
- MetricKit (not used): <https://developer.apple.com/documentation/metrickit>
- Rejected alternatives: <https://github.com/apple/swift-metrics>,
  <https://github.com/swift-server/swift-prometheus>,
  <https://github.com/open-telemetry/opentelemetry-swift>

Not verified:

- How long macOS keeps `notice` lines for this subsystem. The system controls
  retention.
- Whether Instruments shows p95 for signpost intervals directly. Copy
  Diagnostics gives p95 in any case.
- Whether MetricKit delivers reports to Developer ID apps. A third-party
  issue says metrics are shared only for App Store apps
  (<https://github.com/getsentry/sentry-cocoa/issues/1661>). Not needed for
  this design.
- Checked 2026-12-31 on macOS 27.3.1: `OSLogStore` with the current-process
  scope returns log lines but no signpost entries. So the fallback applies:
  `SwitchTrace` also writes `evt=switch.end outcome=<o> ms=<n>`. See
  `docs/plans/diagnostics.md`.
- WWDC20 session 10168 and WWDC23 session 10226: transcripts not read.
