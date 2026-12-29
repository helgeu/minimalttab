# Observability

Status: spec, waiting for owner approval. Issue: `mtt-zp3.110`.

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
  - `TelemetrySink`: a `struct` of three closures (`event`, `interval`,
    `count`). This is the neutral interface.
  - `TelemetrySink.os`: the live sink. It owns the `Logger` and
    `OSSignposter` values. It is the only file that imports `os` for telemetry.
  - `TelemetrySink.recording`: a test sink that appends to an array.
  - `LogStoreReader`: reads `OSLogStore` and returns `[TelemetryRecord]`.
  - The decorators, one per adapter.

Reason: the event values and the fold are pure and need unit tests, so they
belong in Core. Writing to the log is I/O, so the sink belongs in Shell.
Core never calls the sink. Core code stays free of telemetry calls.

```swift
// Shell/Telemetry/TelemetrySink.swift
struct TelemetrySink: Sendable {
  var event: @Sendable (TelemetryEvent) -> Void
  var count: @Sendable (TelemetryEvent) -> Void
  var interval: @Sendable (IntervalName) -> IntervalHandle
}
```

`count` writes the same line as `event` at level `.notice`. The fold counts
these lines. `count` exists so that the call site shows the intent.

### Decorator placement

The composition root (`App/AppDelegate.swift`) builds each adapter, wraps it
in its decorator, and passes the wrapped value on. Only decorators and the
composition root see `TelemetrySink`.

```swift
// App/AppDelegate.swift (composition root)
let sink = TelemetrySink.os
let reader = WindowReader.live.observed(by: sink)
let tap = HotkeyTap(onEvent: handle).observed(by: sink)
```

| Adapter | Decorator records |
|---|---|
| AX window read (`AppWorker`) | `ax.read`, `ax.read.failed`, `ax.subscribe.failed`, `ax.unresponsive`, `ax.responsive`, interval `ax.read` |
| Window cache (`WindowCacheStore`) | `cache.started`, `app.launched`, `app.terminated`, `cache.snapshot` |
| Hotkey tap (`HotkeyTap`) | `tap.created`, `tap.failed`, `tap.disabled`, `tap.stopped`, interval `switch` begin |
| Switcher panel (`SwitcherController`) | `panel.shown`, intervals `list`, `render`, `switch` end |
| Focus (`WindowFocuser`) | `focus`, `focus.target.gone` |
| Permission, login item | `permission.changed`, `settings.open.failed`, `login.item.failed` |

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
(the owner needs them for Q1). Window titles are private and never go into
Copy diagnostics.

| Event | Level | Fields | Meaning |
|---|---|---|---|
| `app.started` | notice | `version`, `build`, `macos` | App launch |
| `cache.started` | notice | `apps` | Window cache start |
| `cache.snapshot` | notice | `total`, `apps`, `per_app` (`pid:count` list) | Cache content when the panel opens (Q1) |
| `app.launched` | info | `pid`, `app` | Workspace launch event |
| `app.terminated` | info | `pid`, `total` | Workspace terminate event |
| `ax.read` | notice | `pid`, `app`, `windows`, `ms` | One AX window read finished |
| `ax.read.failed` | notice | `pid`, `app`, `code`, `attempt` | AX read returned an error |
| `ax.subscribe.failed` | notice | `pid`, `notification`, `code` | AXObserver subscribe failed |
| `ax.unresponsive` | notice | `pid`, `code` | AX timeout for an app |
| `ax.responsive` | notice | `pid` | App answers AX again |
| `tap.created` | notice | none | Event tap installed |
| `tap.failed` | error | none | Event tap creation failed |
| `tap.disabled` | error | `reason` (`timeout`, `user_input`) | macOS disabled the tap (Q3) |
| `tap.stopped` | notice | none | Event tap removed |
| `panel.shown` | notice | `rows`, `step` | Panel visible |
| `focus` | notice | `pid`, `steps` | Focus plan run |
| `focus.target.gone` | notice | `pid` | Window closed before focus |
| `permission.changed` | notice | `allowed` | Permission state change |
| `settings.open.failed` | error | none | System Settings did not open |
| `login.item.failed` | error | `error` | SMAppService change failed |

`debug` lines in the current code (per-change cache updates) stay at `debug`
level with names `cache.change` and `focus.observed`. The fold ignores them.

## Signposts

Subsystem as above, category `PointsOfInterest`, so that Instruments shows
them in the Points of Interest track.

| Interval | Begin | End | Parent |
|---|---|---|---|
| `switch` | Option+Tab key-down in the tap | Panel visible (`panel.shown`) | none |
| `list` | Start of the ordered list build | List ready | `switch` |
| `render` | Start of panel layout | Panel visible | `switch` |
| `ax.read` | AX read for one app starts | Read ends | none |

Note: the switcher builds the list from the window cache, not from a live AX
read. So the child of `switch` is `list`, not `ax.list`. AX reads have their
own `ax.read` interval.

If the user releases Option before the panel shows, the `switch` interval
ends with `outcome=cancelled`. The fold excludes these from Q2.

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
- **Percentile method:** nearest rank. Sort the samples. Rank
  `n = ceil(p * count)`. Return element `n - 1`. Return `nil` for no samples.
- **Output:** `OpenMetrics.render(summary) -> String`, ending with `# EOF`.

OpenMetrics names and units:

| Metric | Type | Unit | Labels |
|---|---|---|---|
| `minimalttab_switch_panel_seconds` | summary | seconds | `quantile` = `0.5`, `0.95` |
| `minimalttab_ax_read_seconds` | summary | seconds | `quantile` = `0.5`, `0.95` |
| `minimalttab_event_tap_disabled_total` | counter | 1 | `reason` |
| `minimalttab_ax_read_failures_total` | counter | 1 | `code` |
| `minimalttab_ax_subscribe_failures_total` | counter | 1 | `code` |
| `minimalttab_ax_unresponsive_total` | counter | 1 | none |
| `minimalttab_panel_shown_total` | counter | 1 | none |

Each summary also has `_count` and `_sum`. The window covers the records read
(current process, see limits below).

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
- No window titles. Private fields stay redacted.
- The read runs off the main actor. The menu item shows "Copying…" until done.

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
  Compare `per_app` with the open apps. Look for `ax.read.failed`,
  `ax.subscribe.failed`, or `ax.unresponsive` for the missing pid.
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
  missing begin or end; nearest-rank percentile with 0, 1, 2, 20 samples;
  OpenMetrics output against a fixed text.
- **Decorator (Shell):** each decorator with `TelemetrySink.recording` and a
  fake adapter. Check the events and their order, and that the decorator
  returns the adapter result unchanged.
- **E2E:** one check in `scripts/e2e.sh`. Open the panel once with the
  fixture, then read this process's log with `log show` and find `panel.shown`
  and a `switch` interval end. A Debug-only `--dump-diagnostics` flag prints
  the Copy Diagnostics text, so e2e can check it without the clipboard.

## Implementation order

1. `mtt-zp3.110.1`: sink, line format, window-read and cache decorators. This
   makes the missing-windows bug `mtt-zp3.77` diagnosable first.
2. `mtt-zp3.110.2`: hotkey, panel, focus, and system decorators, signposts,
   guard, `ARCHITECTURE.md` rule.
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
- Whether `OSLogStore` with the current-process scope returns signpost
  entries (`OSLogEntrySignpost`) as well as log lines. Issue 3 checks this
  first. Fallback: the decorator also writes `evt=switch.end ms=<n>`.
- WWDC20 session 10168 and WWDC23 session 10226: transcripts not read.
