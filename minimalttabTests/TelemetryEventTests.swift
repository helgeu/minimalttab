import XCTest

@testable import minimalttab

final class TelemetryEventTests: XCTestCase {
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
}
