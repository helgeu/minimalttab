# Plan: diagnostics fold, OpenMetrics, Copy Diagnostics (mtt-zp3.110.3)

Spec: `docs/OBSERVABILITY.md` (approved). This plan splits the bead into PR-sized
steps and records the signpost check.

## What exists today

- `Core/Telemetry/TelemetryEvent.swift`: one case per catalogue event. `message`
  writes `evt=<name> key=value …`. No case carries a `String` (Mirror test in
  `minimalttabTests/TelemetryTests.swift`).
- `Core/Telemetry/TelemetryRecord.swift`: `TelemetryRecord(date, category, kind,
  name, fields)` and `parse(message:date:kind:)`. Kinds: `event`,
  `intervalBegin`, `intervalEnd`.
- `Shell/Telemetry/TelemetrySink.swift`: `TelemetrySink.osLog` logs each line with
  `privacy: .public`. Signposts use the static name `interval`; the begin message
  is the interval name (`switch`, `list`, `render`, `ax.read`) and the end
  message is only the outcome (`shown`, `cancelled`, `superseded`, `none`).
- `Shell/Telemetry/SwitchTrace.swift`: holds the open `switch` interval.
- `evt=ax.read` already carries `ms`.
- `Shell/UI/StatusMenu.swift`: `makeStatusMenu(…)` builds the menu from values
  and selectors. `App/AppDelegate.swift:195` calls it.
- `App/main.swift`: the Debug-only `--dump-windows` flag. It is the pattern for
  `--dump-diagnostics`.
- Missing: `DiagnosticsSummary`, `percentile`, `OpenMetrics`, `LogStoreReader`,
  the report text, the menu item, the flag.

## Signpost check (open risk from triage)

Question: does `OSLogStore(scope: .currentProcessIdentifier)` return signpost
entries (`OSLogEntrySignpost`)?

Apple documentation: the class page
<https://developer.apple.com/documentation/oslog/oslogentrysignpost> exists, but it
does not say which store scopes include signposts. The page did not render
without JavaScript, so the docs give no answer.

Test on this Mac (planner, 2026-12-31, macOS 27.3.1, read-only, no GUI). A small
command-line Swift program in `$TMPDIR` logged one line with `Logger`, wrote one
`OSSignposter` interval (`beginInterval` and `endInterval`, 20 ms), waited
200 ms, and read `OSLogStore(scope: .currentProcessIdentifier)` from 60 s ago.
Output, with a subsystem predicate:

```text
LOG level=3 cat=panel msg=evt=panel.shown raw=3 listed=3
logs=1 signposts=0
```

Output without a predicate:

```text
LOG level=3 cat=panel msg=evt=panel.shown raw=3 listed=3
LOG level=3 cat=connection msg=[0x…] activating connection: … name=com.apple.OSLogService
logs=2 signposts=0
```

Finding: the current-process store returns log lines but **no** signpost
entries. Use the spec fallback:

- `SwitchTrace` also writes one event `evt=switch.end outcome=<o> ms=<n>` when it
  ends the `switch` interval. The signposts stay for Instruments.
- `ax.read` durations come from the `ms` field of `evt=ax.read`.
- The fold reads only `evt=` lines. It needs no signpost-ID pairing.

Spec change for the acceptance item "interval pairing with missing begin/end":
replace it with "the fold uses only `switch.end` with `outcome=shown`; a
`switch.end` or `ax.read` line with no `ms` or a bad `ms` counts as no sample".
The orchestrator confirms this change with the owner before step 1 merges.

## Privacy

- `LogStoreReader` keeps only `OSLogEntryLog` entries of subsystem
  `io.github.helgeu.minimalttab` whose message parses with
  `TelemetryRecord.parse`. That is an allowlist: a line that is not `evt=…` never
  enters the text.
- `TelemetryEvent` has no `String` fields (Mirror test). So the lines hold pids,
  counts, codes, durations, enums and app names. The report has no app names
  (owner, 2027-01-01, security spike S-4): `app` is not an allowed key, so the
  line keeps `pid` and drops the name. The local log keeps the names. Window
  titles have no path into an event.
- The report is meant for a public issue, and other apps can read the
  clipboard. A preview with an "Include app names" switch (off by default) comes
  later with `mtt-ale.20`.
- The report prints the parsed record again (`date name key=value …`), not the
  raw composed message.
- A canary test builds the report from records next to a `WindowInfo` titled
  `TITLE-CANARY-7f3a` and checks the text has no
  canary.

Copy Diagnostics text, in order:

1. Header: `version`, `build`, `macos`, `uptime_s`, `permission`
   (`allowed`/`denied`), `tap` (`active`/`inactive`), `window` (first and last
   record time).
2. The OpenMetrics text, ending `# EOF`.
3. `notice` and higher `evt=` lines of the last 15 minutes, oldest first. At most
   2000 lines and 256 KB; cut the oldest first and add one line
   `truncated=<n>`.

## Out of scope

- Data from earlier runs (`OSLogStore.local()` needs an entitlement). The owner
  uses `log show`.
- Run-time counters, MetricKit, upload of any kind.
- Other status-menu changes (mtt-jar.17 starts after this bead).

## Steps

Each step is one bead, one branch, one PR. Order: 1 → 2 → 3 → 4 → 5. Steps 1 and
2 can run in parallel.

| # | Bead title | Files | Tests (fail on old code) |
|---|---|---|---|
| 1 | Core: DiagnosticsSummary fold, nearest-rank percentile, OpenMetrics text | new `Core/Telemetry/DiagnosticsSummary.swift`, `Core/Telemetry/OpenMetrics.swift`, `minimalttabTests/DiagnosticsSummaryTests.swift` | fold counts (`tap.disabled` by `reason`, `ax.read.failed` and `ax.subscribe.failed` by `code`, `ax.unresponsive`, `panel.shown`); `switch.end` only with `outcome=shown`; missing or bad `ms` is no sample; `debug` names ignored; percentile with 0/1/2/20 samples (p95 of 20 = element 19) and clamp at p=0 and p=1; OpenMetrics fixed text (`# TYPE` without `_total`, no `# UNIT` for counters, `_count` and `_sum` per summary, ends `# EOF`) |
| 2 | Telemetry: write evt=switch.end with outcome and ms | `Core/Telemetry/TelemetryEvent.swift` (case `switchEnd(outcome:ms:)`), `Shell/Telemetry/SwitchTrace.swift`, `minimalttabTests/TelemetryTests.swift`, `docs/OBSERVABILITY.md` (catalogue row) | `SwitchTrace` test with the recording sink and an injected clock: `shown`, `cancelled`, `superseded` each write one `switch.end` with `ms`; Mirror sample list gets the new case |
| 3 | Core: Copy Diagnostics report text with limits and canary test | new `Core/Telemetry/DiagnosticsReport.swift`, `minimalttabTests/DiagnosticsReportTests.swift` | header order; 15-minute window from an injected `now`; 2001 lines → 2000 and `truncated=1`; 256 KB cut; canary title absent |
| 4 | Shell: LogStoreReader and Debug --dump-diagnostics flag with e2e | new `Shell/Telemetry/LogStoreReader.swift`, `App/main.swift`, `scripts/e2e.sh`, `docs/TESTING.md` | reader maps level and filters subsystem (test with a fake entry source behind a closure port); e2e case `diagnostics`: one panel open, then `--dump-diagnostics` output has `minimalttab_panel_shown_total 1`, a `switch_panel_seconds_count` ≥ 1 and `# EOF` |
| 5 | Status menu: Copy Diagnostics item | `Shell/UI/StatusMenu.swift`, `App/AppDelegate.swift`, `minimalttabTests/StatusMenuTests.swift` (or the existing menu test file) | item present with title `Copy Diagnostics`; action reads off the main actor, title shows `Copying…` until done, then puts the text on the pasteboard (pasteboard behind a closure port) |

Note for step 4: `--dump-diagnostics` runs in a second process, and the
current-process store sees only its own process. So the flag must run inside the
running app instance: the e2e sends the flag to a fresh app launch that opens
the panel itself, or the app writes the report to `--result-file` on a
Debug-only trigger. The implementer picks one, proves it in e2e, and records it
in the PR.

Decision for step 4 (mtt-zp3.110.3.4): the first option. `--dump-diagnostics` starts the
app as usual. After a 2 s start-up wait (`--settle <s>`) it sends `show` and `hide` through
`hotkey.onEffect` (the same decorated path as a key press), reads its own store with
`LogStoreReader`, prints the report and exits. The e2e case `diagnostics` proves it.

## Collision risk

Checked 2026-12-31 (`gh pr list`, `bd list --status in_progress`). Open PRs are
retro docs only.

- Step 4 edits `scripts/e2e.sh` and `docs/TESTING.md`. Other work edits them now.
  Start step 4 after that work merges, or run `scripts/merge-main.sh` first.
- Step 4 edits `App/main.swift` next to the `--dump-windows` block
  (WindowDumpRunner work, mtt-zp3.160.1). Add a separate `#if DEBUG` block.
- Step 5 edits `StatusMenu.swift` and `AppDelegate.swift`. mtt-jar.17 also edits
  `StatusMenu.swift` and starts after this bead; keep that order.
- Step 2 edits `TelemetryEvent.swift` and `TelemetryTests.swift`; no open work
  touches them.
- No step touches `WindowCacheStore.swift`, `AXReadLedger`, `PermissionMenu`
  tests, `PLAN.md` or `GOTCHAS.md`.
