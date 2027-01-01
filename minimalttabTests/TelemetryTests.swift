import XCTest

@testable import minimalttab

final class TelemetryTests: XCTestCase {
  private let safari = RunningAppRecord(pid: 7, displayName: "Safari")

  private var samples: [TelemetryEvent] {
    let name = AppName(safari)
    return [
      .appStarted(
        version: AppVersion("1.2.3"), build: AppVersion("1.2"),
        macos: AppVersion(parts: [27, 2, 1])),
      .cacheChange(total: Count(5)),
      .spaceChanged(apps: Count(9)),
      .hiddenScan(pids: Count(2), windows: Count(5), duration: Milliseconds(37)),
      .hiddenFocus(pid: Pid(7), outcome: .gaveUp, attempt: Count(3)),
      .cacheSeeded(onScreen: Count(6), numbers: .available),
      .hotkeyEffect(.select(step: -2)),
      .switchEnd(outcome: .shown, duration: Milliseconds(41)),
      .tapCreated, .tapFailed, .tapDisabled(reason: .userInput), .tapStopped,
      .focus(pid: Pid(7), steps: Count(3)), .focusObserved(pid: Pid(7)),
      .focusTargetGone(pid: Pid(7)),
      .permissionChanged(allowed: true), .settingsOpenFailed,
      .loginItemFailed(code: ErrorCode(domain: .serviceManagement, code: 1)),
      .updateDisabled(reason: .noFeed), .updateCheck,
      .updateFound(version: AppVersion("999999")), .updateNone,
      .updateFailed(code: ErrorCode(domain: .other, code: 4)), .statusIconFallback,
      .cacheStarted(apps: Count(4)),
      .cacheSnapshot(
        total: Count(5), apps: Count(2),
        perApp: [PidCount(pid: Pid(7), count: Count(3)), PidCount(pid: Pid(9), count: Count(2))],
        untracked: [Pid(11), Pid(12)]),
      .cacheGap(gaps: [PidGap(pid: Pid(7), windowServer: Count(3), cached: Count(2))]),
      .appLaunched(pid: Pid(7), app: name),
      .appTerminated(pid: Pid(7), total: Count(2)),
      .axRead(pid: Pid(7), app: name, windows: Count(3), duration: Milliseconds(41)),
      .axReadFailed(pid: Pid(7), app: name, code: AXCode(-25204), attempt: Attempt(2)),
      .axRoleReadFailed(
        pid: Pid(7), app: name, window: WindowRef(30_064_771_073), code: AXCode(-25204),
        count: Count(1)),
      .axAttributeReadFailed(
        pid: Pid(7), app: name, window: WindowRef(30_064_771_073), attribute: .title,
        code: AXCode(-25204), count: Count(1)),
      .axSubscribeFailed(pid: Pid(7), notification: .windowCreated, code: AXCode(-25205)),
      .axUnresponsive(pid: Pid(7), code: AXCode(-25204)),
      .axResponsive(pid: Pid(7)),
      .axNotified(pid: Pid(7), notification: .elementDestroyed),
      .unminimizeWait(
        pid: Pid(7), subscribed: false, outcome: .timedOut, duration: Milliseconds(500)),
      .panelShown(raw: Count(5), listed: Count(4), step: -1, visible: Count(4)),
    ]
  }

  /// No `default`: adding a case to `TelemetryEvent` breaks the build here, so the
  /// sample list above must grow with it.
  private func exhaustive(_ event: TelemetryEvent) {
    switch event {
    case .cacheStarted, .cacheSnapshot, .cacheGap, .appLaunched, .appTerminated, .axRead,
      .axReadFailed,
      .axRoleReadFailed, .axAttributeReadFailed, .axSubscribeFailed, .axUnresponsive,
      .axResponsive, .axNotified, .unminimizeWait, .panelShown,
      .appStarted, .cacheChange, .spaceChanged, .hiddenScan, .hiddenFocus,
      .cacheSeeded, .tapCreated, .tapFailed, .tapDisabled, .tapStopped, .hotkeyEffect,
      .switchEnd, .focus,
      .focusObserved,
      .focusTargetGone, .permissionChanged, .settingsOpenFailed, .loginItemFailed,
      .updateDisabled, .updateCheck, .updateFound, .updateNone, .updateFailed, .statusIconFallback:
      break
    }
  }

  /// The report allows every event field key except `app`: it has no app names (owner, 2027-01-01).
  func testReportAllowsEveryFieldKeyOfEveryEventExceptApp() {
    let keys = samples.flatMap { event in
      event.message.split(separator: " ").dropFirst().compactMap {
        $0.split(separator: "=", maxSplits: 1).first.map(String.init)
      }
    }
    XCTAssertEqual(Set(keys).subtracting(DiagnosticsReport.allowedKeys), ["app"])
  }

  func testNamesSetEqualsTheNamesOfAllCases() {
    XCTAssertEqual(TelemetryEvent.names, Set(samples.map(\.name)))
  }

  func testSamplesCoverEveryCase() {
    samples.forEach(exhaustive)
    XCTAssertEqual(Set(samples.map(\.name)).count, samples.count)
  }

  // MARK: line format

  func testAxReadLineFormat() {
    XCTAssertEqual(
      TelemetryEvent.axRead(
        pid: Pid(7), app: AppName(safari), windows: Count(3), duration: Milliseconds(41)
      ).message,
      "evt=ax.read pid=7 app=Safari windows=3 ms=41")
  }

  func testAxNotifiedLineNamesTheNotificationAndIsDebug() {
    let event = TelemetryEvent.axNotified(pid: Pid(7), notification: .elementDestroyed)
    XCTAssertEqual(event.message, "evt=ax.notified pid=7 notification=element_destroyed")
    XCTAssertEqual(event.level, .debug)
  }

  func testUnminimizeWaitLine() {
    let event = TelemetryEvent.unminimizeWait(
      pid: Pid(7), subscribed: false, outcome: .timedOut, duration: Milliseconds(500))
    XCTAssertEqual(
      event.message, "evt=focus.unminimize pid=7 subscribed=false outcome=timed_out ms=500")
    XCTAssertEqual(event.level, .debug)
    XCTAssertEqual(event.category, "focus")
  }

  func testSwitchEndLine() {
    XCTAssertEqual(
      TelemetryEvent.switchEnd(outcome: .shown, duration: Milliseconds(41)).message,
      "evt=switch.end outcome=shown ms=41")
    XCTAssertEqual(
      TelemetryEvent.switchEnd(outcome: .superseded, duration: Milliseconds(0)).level, .notice)
  }

  func testMillisecondsRoundToNearestAndClampAtZero() {
    XCTAssertEqual(Milliseconds(elapsed: .microseconds(41_400)).value, 41)
    XCTAssertEqual(Milliseconds(elapsed: .microseconds(41_500)).value, 42)
    XCTAssertEqual(Milliseconds(elapsed: .seconds(2)).value, 2000)
    XCTAssertEqual(Milliseconds(elapsed: .zero).value, 0)
    XCTAssertEqual(Milliseconds(elapsed: .milliseconds(-5)).value, 0)
  }

  func testMillisecondsSaturateForAHugeDuration() {
    XCTAssertEqual(Milliseconds(elapsed: .seconds(Int64.max)).value, Int.max)
    XCTAssertEqual(Milliseconds(elapsed: .seconds(Int64.max / 1000 + 1)).value, Int.max)
    XCTAssertEqual(Milliseconds(elapsed: .seconds(Int64.min)).value, 0)
    XCTAssertEqual(
      Milliseconds(elapsed: .seconds(Int64.max / 1000) + .milliseconds(900)).value, Int.max)
    XCTAssertEqual(
      Milliseconds(elapsed: .seconds(Int64.max / 1000)).value, 9_223_372_036_854_775_000)
  }

  func testSpaceChangedLine() {
    XCTAssertEqual(TelemetryEvent.spaceChanged(apps: Count(9)).message, "evt=space.changed apps=9")
  }

  func testHiddenWindowLines() {
    XCTAssertEqual(
      TelemetryEvent.hiddenScan(pids: Count(2), windows: Count(5), duration: Milliseconds(37))
        .message,
      "evt=hidden.scan pids=2 windows=5 ms=37")
    XCTAssertEqual(
      TelemetryEvent.hiddenFocus(pid: Pid(7), outcome: .gaveUp, attempt: Count(3)).message,
      "evt=hidden.focus pid=7 outcome=gave_up attempt=3")
  }

  func testSnapshotListsUseDashWhenEmpty() {
    let event = TelemetryEvent.cacheSnapshot(
      total: Count(0), apps: Count(0), perApp: [], untracked: [])
    XCTAssertEqual(event.message, "evt=cache.snapshot total=0 apps=0 per_app=- untracked=-")
  }

  func testAppNameKeepsNoSpacesOrEquals() {
    let app = RunningAppRecord(pid: 1, displayName: "My App=1")
    XCTAssertEqual(AppName(app).token, "My_App_1")
  }

  func testAppNameKeepsNoCommaSoListsStayWhole() {
    let app = RunningAppRecord(pid: 1, displayName: "Pages, Numbers")
    XCTAssertEqual(AppName(app).token, "Pages__Numbers")
  }

  func testEveryEventParsesBackToItsRecord() throws {
    for event in samples {
      let record = try XCTUnwrap(TelemetryRecord.parse(message: event.message))
      XCTAssertEqual(record.name, event.name)
      XCTAssertEqual(record.category, event.category)
      XCTAssertEqual(record.kind, .event)
      XCTAssertEqual(
        record.fields, Dictionary(uniqueKeysWithValues: event.fields.map { ($0.key, $0.value) }))
    }
  }

  func testParseRejectsOtherText() {
    XCTAssertNil(TelemetryRecord.parse(message: "window cache started"))
    XCTAssertNil(TelemetryRecord.parse(message: "evt= pid=1"))
    XCTAssertNil(TelemetryRecord.parse(message: "evt=ax.read stray"))
  }

  func testCategoryIsFirstPartOfName() {
    XCTAssertEqual(
      TelemetryEvent.panelShown(raw: Count(1), listed: Count(1), step: 1, visible: Count(1))
        .category,
      "panel")
    XCTAssertEqual(TelemetryEvent.axResponsive(pid: Pid(1)).category, "ax")
  }

  // MARK: privacy

  func testNoEventCarriesAStringOrSubstring() {
    for event in samples {
      assertNoText(in: event, path: event.name)
    }
  }

  private func assertNoText(in value: Any, path: String) {
    XCTAssertFalse(value is String, "\(path) is a String")
    XCTAssertFalse(value is Substring, "\(path) is a Substring")
    for child in Mirror(reflecting: value).children {
      assertNoText(in: child.value, path: "\(path).\(child.label ?? "_")")
    }
  }

  // MARK: cache snapshot

  private func window(_ id: UInt64, pid: Int32, title: String = "T") -> WindowInfo {
    WindowInfo(
      id: id, windowID: nil, pid: pid, bundleID: nil, appName: "", title: title,
      isMinimized: false, isAppHidden: false, role: "AXWindow", subrole: "AXStandardWindow")
  }

  private func cache() -> WindowCache {
    var cache = WindowCache()
    cache.apps[7] = AppRecord(pid: 7, bundleID: nil, appName: "Safari", isHidden: false)
    cache.apps[9] = AppRecord(pid: 9, bundleID: nil, appName: "Notes", isHidden: false)
    cache.windows = [
      window(1, pid: 7, title: "TITLE-CANARY-7f3a"), window(2, pid: 7), window(3, pid: 11),
    ]
    return cache
  }

  func testSnapshotCountsAndUntracked() {
    let event = CacheSnapshot.event(cache: cache(), runningRegular: [12, 7, 9, 11])
    XCTAssertEqual(
      event.message,
      "evt=cache.snapshot total=3 apps=2 per_app=7:2,11:1 untracked=9,12")
  }

  func testGapListsAppsWithMoreWindowServerWindowsThanCached() {
    let event = CacheSnapshot.gapEvent(
      cache: cache(), windowServerCounts: [7: 3, 9: 0, 11: 5, 99: 4])
    XCTAssertEqual(event?.message, "evt=cache.gap gaps=7:3/2")
  }

  func testNoGapWhenCacheHoldsAllWindows() {
    XCTAssertNil(CacheSnapshot.gapEvent(cache: cache(), windowServerCounts: [7: 2, 9: 0]))
  }

  // MARK: decorators

  func testWorkerObserverRecordsReadInOrder() {
    let recorder = TelemetrySink.Recorder()
    let dates = DateSequence([0, 0.25])
    let report = AppWorkerObserver.observed(
      by: .recording(into: recorder), app: safari, clock: { dates.next() })
    report(.readBegan)
    report(.readSucceeded(windows: 3))
    XCTAssertEqual(recorder.intervals, ["begin ax.read", "end ax.read"])
    XCTAssertEqual(recorder.messages, ["evt=ax.read pid=7 app=Safari windows=3 ms=250"])
  }

  func testWorkerObserverRecordsFailureAndRecovery() {
    let recorder = TelemetrySink.Recorder()
    let report = AppWorkerObserver.observed(by: .recording(into: recorder), app: safari)
    report(.readBegan)
    report(.readFailed(code: -25204, attempt: 1))
    report(.roleReadFailed(window: 5, code: -25204, count: 3))
    report(.attributeReadFailed(window: 5, attribute: .minimized, code: -25204, count: 2))
    report(.subscribeFailed(notification: "AXWindowCreated", code: -25205))
    report(.unresponsive(code: -25204))
    report(.responsive)
    XCTAssertEqual(
      recorder.messages,
      [
        "evt=ax.read.failed pid=7 app=Safari code=-25204 attempt=1",
        "evt=ax.role.failed pid=7 app=Safari window=5 code=-25204 count=3",
        "evt=ax.attr.failed pid=7 app=Safari window=5 attr=minimized code=-25204 count=2",
        "evt=ax.subscribe.failed pid=7 notification=window_created code=-25205",
        "evt=ax.unresponsive pid=7 code=-25204",
        "evt=ax.responsive pid=7",
      ])
    XCTAssertEqual(recorder.intervals, ["begin ax.read", "end ax.read"])
  }

  func testWorkerObserverRecordsNotificationAndUnminimizeWait() {
    let recorder = TelemetrySink.Recorder()
    let report = AppWorkerObserver.observed(by: .recording(into: recorder), app: safari)
    report(.notified(notification: "AXUIElementDestroyed"))
    report(.notified(notification: "AXSomethingNew"))
    report(.unminimizeWaited(subscribed: false, outcome: .done, milliseconds: 100))
    XCTAssertEqual(
      recorder.messages,
      [
        "evt=ax.notified pid=7 notification=element_destroyed",
        "evt=ax.notified pid=7 notification=other",
        "evt=focus.unminimize pid=7 subscribed=false outcome=done ms=100",
      ])
  }

  @MainActor
  func testCacheObserverRecordsAndForwardsUnchanged() {
    let recorder = TelemetrySink.Recorder()
    nonisolated(unsafe) var forwarded: [String] = []
    let inner = WindowCacheObserver(
      started: { forwarded.append("started \($0)") },
      launched: { forwarded.append("launched \($0.pid)") },
      terminated: { forwarded.append("terminated \($0) \($1)") },
      workerReport: { _ in { _ in } })
    let observer = inner.observed(by: .recording(into: recorder))
    observer.launched(safari)
    observer.started(1)
    observer.terminated(7, 0)
    XCTAssertEqual(
      recorder.messages,
      [
        "evt=app.launched pid=7 app=Safari", "evt=cache.started apps=1",
        "evt=app.terminated pid=7 total=0",
      ])
    XCTAssertEqual(forwarded, ["launched 7", "started 1", "terminated 7 0"])
  }

  func testPanelObserverLogsSnapshotThenShown() {
    let recorder = TelemetrySink.Recorder()
    let didShow = PanelObserver.observed(
      by: .recording(into: recorder), cache: { self.cache() }, runningRegular: { [7, 9, 12] })
    didShow(2, 1, 2)
    XCTAssertEqual(
      recorder.messages,
      [
        "evt=cache.snapshot total=3 apps=2 per_app=7:2,11:1 untracked=9,12",
        "evt=panel.shown raw=3 listed=2 step=1 visible=2",
      ])
  }

  func testPanelObserverLogsGapFromWindowServerCountsOffTheMainThread() {
    let recorder = TelemetrySink.Recorder()
    let didShow = PanelObserver.observed(
      by: .recording(into: recorder), cache: { self.cache() }, runningRegular: { [7, 9, 12] },
      windowServerCounts: {
        XCTAssertFalse(Thread.isMainThread)
        return [7: 3]
      })
    didShow(2, 1, 2)
    let deadline = Date().addingTimeInterval(5)
    while !recorder.messages.contains("evt=cache.gap gaps=7:3/2") && Date() < deadline {
      usleep(1000)
    }
    XCTAssertTrue(recorder.messages.contains("evt=cache.gap gaps=7:3/2"))
  }

  func testWindowTitleCanaryNeverReachesAMessage() {
    let recorder = TelemetrySink.Recorder()
    let sink = TelemetrySink.recording(into: recorder)
    PanelObserver.observed(by: sink, cache: { self.cache() }, runningRegular: { [7, 9] })(3, 1, 3)
    let report = AppWorkerObserver.observed(by: sink, app: safari)
    report(.readBegan)
    report(.readSucceeded(windows: cache().windows.count))
    XCTAssertFalse(recorder.messages.isEmpty)
    for message in recorder.messages {
      XCTAssertFalse(message.contains("TITLE-CANARY-7f3a"), message)
    }
  }

  func testRecordingSinkCountsIntervals() {
    let recorder = TelemetrySink.Recorder()
    let sink = TelemetrySink.recording(into: recorder)
    sink.interval(.switch).end()
    XCTAssertEqual(recorder.intervals, ["begin switch", "end switch"])
  }
}

private final class DateSequence: @unchecked Sendable {
  private let lock = NSLock()
  private var values: [TimeInterval]

  init(_ values: [TimeInterval]) { self.values = values }

  func next() -> Date {
    lock.lock()
    defer { lock.unlock() }
    return Date(timeIntervalSinceReferenceDate: values.removeFirst())
  }
}
