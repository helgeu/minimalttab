import Foundation
import XCTest

@testable import minimalttab

final class DiagnosticsReportTests: XCTestCase {
  private let facts = DiagnosticsFacts(
    version: "1.2.0", build: "42", macOS: "27.3.1", uptimeSeconds: 90,
    accessibilityAllowed: true, eventTap: "running")

  private func render(_ lines: [String], maxLines: Int = 2000, maxBytes: Int = 256 * 1024)
    -> String
  {
    DiagnosticsReport.render(
      facts: facts, summary: DiagnosticsSummary(), lines: lines, maxLines: maxLines,
      maxBytes: maxBytes)
  }

  func testHeaderMetricsThenLines() {
    let text = render(["evt=tap.disabled reason=timeout"])
    XCTAssertTrue(
      text.hasPrefix(
        "MinimAltTab diagnostics\nversion=1.2.0 build=42 macos=27.3.1\nuptime_s=90\n"
          + "accessibility=allowed\nevent_tap=running\n\n# TYPE"))
    XCTAssertTrue(text.hasSuffix("# EOF\n\nevt=tap.disabled reason=timeout\n"))
  }

  func testCanaryTitleAndEmailNeverReachText() {
    let title = "TITLE-CANARY-7f3a"
    let email = "jane.doe@example.com"
    let text = render([
      "evt=focus pid=1 title=\(title)",
      "evt=focus pid=2 title=\(title) steps=1",
      "evt=ax.read pid=3 app=\(email) windows=1 ms=4",
      "evt=ax.read pid=3 app=/Users/jane/secret windows=1 ms=4",
      "evt=ax.read pid=3 app=Safari windows=1 ms=4",
      "evt=jane.doe@example.com pid=1",
      "evt=/Users/jane/x",
      "window title \(title) \(email)",
      "evt=focus note=\(title) mail=\(email)",
    ])
    XCTAssertFalse(text.contains(title))
    XCTAssertFalse(text.contains(email))
    XCTAssertFalse(text.contains("jane"))
    XCTAssertTrue(text.contains("evt=ax.read pid=3 windows=1 ms=4"))
    XCTAssertTrue(text.contains("evt=focus pid=2 steps=1"))
  }

  private func line(_ key: String, _ value: String, event: String = "focus") -> String {
    "evt=\(event) \(key)=\(value)"
  }

  func testNumericKeysRedactEveryValueThatIsNotANumber() {
    let bad = [
      "C:\\Users\\x", "Users/x", "jane", "10.0.0.1", "192.168.1.20", "deadbeefcafe1234",
      "a=b\"c", "1.5", "12a", "", "--1", "٣",
    ]
    for key in ["pid", "steps", "ms", "windows", "count", "window", "apps", "total"] {
      for value in bad {
        let text = render([line(key, value)])
        XCTAssertTrue(text.hasSuffix("\nevt=focus \(key)=<redacted>\n"), "\(key)=\(value)")
      }
    }
  }

  func testNumericKeysKeepNumbers() {
    for value in ["0", "42", "-25204", "18446744073709551615"] {
      let text = render([line("window", value)])
      XCTAssertTrue(text.hasSuffix("\nevt=focus window=\(value)\n"), value)
    }
  }

  func testListKeysNeedTheListShape() {
    let good = [
      "evt=cache.snapshot total=3 apps=2 per_app=10:2,11:1 untracked=-",
      "evt=cache.snapshot total=3 apps=2 per_app=- untracked=5,6",
      "evt=cache.gap gaps=10:3/2,11:1/0",
    ]
    for entry in good { XCTAssertTrue(render([entry]).hasSuffix("\n" + entry + "\n"), entry) }
    XCTAssertTrue(
      render(["evt=cache.gap gaps=jane"]).hasSuffix("evt=cache.gap gaps=<redacted>\n"))
    XCTAssertTrue(
      render(["evt=cache.snapshot per_app=10:jane"]).hasSuffix("per_app=<redacted>\n"))
    XCTAssertTrue(
      render(["evt=cache.snapshot untracked=1.2.3.4"]).hasSuffix("untracked=<redacted>\n"))
  }

  func testEnumKeysAcceptOnlyTheirWords() {
    let good = [
      "evt=ax.attr.failed pid=7 window=5 attr=subrole code=-1 count=2",
      "evt=ax.subscribe.failed pid=7 notification=title_changed code=-25205",
      "evt=tap.disabled reason=user_input", "evt=update.disabled reason=no_key",
      "evt=hotkey.effect kind=commit step=2", "evt=switch.end outcome=shown ms=4",
      "evt=hidden.focus pid=1 outcome=gave_up attempt=3", "evt=permission.changed allowed=true",
      "evt=cache.seeded on_screen=2 numbers=missing", "evt=login.item.failed code=posix:13",
    ]
    for entry in good { XCTAssertTrue(render([entry]).hasSuffix("\n" + entry + "\n"), entry) }
    for (key, event) in [
      ("attr", "ax.attr.failed"), ("notification", "ax.subscribe.failed"),
      ("reason", "tap.disabled"), ("kind", "hotkey.effect"), ("outcome", "switch.end"),
      ("allowed", "permission.changed"), ("numbers", "cache.seeded"), ("code", "ax.unresponsive"),
    ] {
      for value in ["jane", "Users/x", "10.0.0.1", "C:\\x", "timeout2"] {
        let text = render([line(key, value, event: event)])
        XCTAssertTrue(text.hasSuffix("\(key)=<redacted>\n"), "\(key)=\(value)")
      }
    }
  }

  func testErrorCodeNeedsAKnownDomainAndANumber() {
    for value in ["jane:5", "Users/x:5", "cocoa:x", "cocoa:", ":5", "posix:1:2", "Cocoa:5"] {
      let text = render([line("code", value, event: "login.item.failed")])
      XCTAssertTrue(text.hasSuffix("\nevt=login.item.failed code=<redacted>\n"), value)
    }
    for domain in ErrorCode.Domain.allCases {
      let entry = "evt=login.item.failed code=\(domain.rawValue):-5"
      XCTAssertTrue(render([entry]).hasSuffix("\n" + entry + "\n"), entry)
    }
  }

  func testAllowedKeyWithoutAShapeIsRedacted() {
    let out = DiagnosticsReport.sanitize(
      "evt=focus pid=1 steps=2", allowedKeys: ["pid", "steps"],
      shapes: ["pid": .integer])
    XCTAssertEqual(out, "evt=focus pid=1 steps=<redacted>")
  }

  func testEventTapFactGenericRule() {
    for value in [
      "C:\\Users\\x", "Users/x", "~x", "10.0.0.1", "::1", "::ffff:1.2.3.4", "fe80::1%en0",
      "10.0.0.1:80", "deadbeefcafe1234", "0x00ff00ff00ff",
      "123e4567-e89b-12d3-a456-426614174000", "a=b\"c", "a\0b", "a\tb", "jane@example.com",
    ] {
      var bad = facts
      bad.eventTap = value
      let text = DiagnosticsReport.render(facts: bad, summary: DiagnosticsSummary(), lines: [])
      XCTAssertTrue(text.contains("\nevent_tap=<redacted>\n"), value)
    }
    for value in ["active", "inactive", "Été"] {
      var good = facts
      good.eventTap = value
      let text = DiagnosticsReport.render(facts: good, summary: DiagnosticsSummary(), lines: [])
      XCTAssertTrue(text.contains("\nevent_tap=\(value)\n"), value)
    }
  }

  func testAppNameNeverReachesTheReportForEveryEventWithAnAppField() {
    let canary = "Secret VPN Tool"
    let app = AppName(RunningAppRecord(pid: 4, displayName: canary))
    let window = WindowRef(5)
    let events: [TelemetryEvent] = [
      .appLaunched(pid: Pid(4), app: app),
      .axRead(pid: Pid(4), app: app, windows: Count(2), ms: Milliseconds(7)),
      .axReadFailed(pid: Pid(4), app: app, code: AXCode(-25204), attempt: Attempt(1)),
      .axRoleReadFailed(
        pid: Pid(4), app: app, window: window, code: AXCode(-25204), count: Count(2)),
      .axAttributeReadFailed(
        pid: Pid(4), app: app, window: window, attribute: .title, code: AXCode(-25204),
        count: Count(2)),
    ]
    for event in events {
      XCTAssertTrue(event.message.contains("app=Secret"), "the local log keeps the name")
      let text = render([event.message])
      XCTAssertFalse(text.contains("Secret"), event.message)
      XCTAssertFalse(text.contains("VPN"), event.message)
      XCTAssertFalse(text.contains(" app="), event.message)
      XCTAssertTrue(text.contains("evt=\(event.name) pid=4"), event.message)
    }
  }

  func testAppIsNotAnAllowedKey() {
    XCTAssertFalse(DiagnosticsReport.allowedKeys.contains("app"))
    XCTAssertNil(DiagnosticsValueShape.byKey["app"])
    XCTAssertEqual(
      DiagnosticsReport.sanitize("evt=ax.read pid=3 app=Safari windows=1 ms=4"),
      "evt=ax.read pid=3 windows=1 ms=4")
  }

  func testLongListIsCutAfterTheWholeValueIsChecked() {
    let list = (1...40).map { "\($0):1" }.joined(separator: ",")
    let text = render(["evt=cache.snapshot per_app=\(list)"])
    XCTAssertTrue(text.hasSuffix("per_app=\(list.prefix(DiagnosticsReport.maxValueLength))\n"))
  }

  func testHeaderFactsFollowTheirShape() {
    var bad = facts
    bad.version = "jane"
    bad.build = "10.0.0.1.2.3.4"
    bad.macOS = "C:\\x"
    let text = DiagnosticsReport.render(facts: bad, summary: DiagnosticsSummary(), lines: [])
    XCTAssertTrue(
      text.hasPrefix(
        "MinimAltTab diagnostics\nversion=<redacted> build=<redacted> macos=<redacted>\n"))
  }

  func testEveryAllowedKeyHasAShape() {
    XCTAssertEqual(Set(DiagnosticsValueShape.byKey.keys), DiagnosticsReport.allowedKeys)
  }

  func testEveryEventFieldOfTheCatalogueSurvivesTheReport() {
    let events: [TelemetryEvent] = [
      .appStarted(
        version: AppVersion("1.2.3"), build: AppVersion("42"), macos: AppVersion("27.3.1")),
      .cacheSnapshot(
        total: Count(3), apps: Count(2), perApp: [PidCount(pid: Pid(1), count: Count(2))],
        untracked: [Pid(9)]),
      .cacheGap(gaps: [PidGap(pid: Pid(1), windowServer: Count(3), cached: Count(2))]),
      .axRead(
        pid: Pid(4), app: AppName(RunningAppRecord(pid: 4, displayName: "Visual Studio Code")),
        windows: Count(2), ms: Milliseconds(7)),
      .axReadFailed(
        pid: Pid(4), app: AppName(RunningAppRecord(pid: 4, displayName: "Zoom")),
        code: AXCode(-25204), attempt: Attempt(2)),
      .axSubscribeFailed(pid: Pid(4), notification: .windowCreated, code: AXCode(-25204)),
      .hotkeyEffect(.show(step: 1)),
      .loginItemFailed(code: ErrorCode(domain: .serviceManagement, code: 1)),
      .updateDisabled(reason: .debugBuild),
      .hiddenFocus(pid: Pid(1), outcome: .gaveUp, attempt: Count(2)),
      .switchEnd(outcome: .cancelled, ms: Milliseconds(3)),
      .permissionChanged(allowed: false),
      .cacheSeeded(onScreen: Count(1), numbers: .available),
      .unminimizeWait(pid: Pid(1), subscribed: true, outcome: .timedOut, ms: Milliseconds(500)),
      .axNotified(pid: Pid(1), notification: .elementDestroyed),
    ]
    for event in events {
      let expected = event.message.split(separator: " ").filter { !$0.hasPrefix("app=") }
        .joined(separator: " ")
      XCTAssertTrue(render([event.message]).hasSuffix("\n" + expected + "\n"), event.message)
    }
  }

  func testAttributeFailureLineKeepsItsAttrField() {
    let line = "evt=ax.attr.failed pid=7 window=5 attr=minimized code=-25204 count=2"
    XCTAssertTrue(render([line]).hasSuffix("\n" + line + "\n"))
  }

  func testCanaryInHeaderFactsIsRedacted() {
    var bad = facts
    bad.eventTap = "jane@example.com"
    let text = DiagnosticsReport.render(facts: bad, summary: DiagnosticsSummary(), lines: [])
    XCTAssertFalse(text.contains("jane"))
  }

  func testLineLimitKeepsNewestAndAddsTruncatedMarker() {
    let lines = (1...5).map { "evt=focus pid=\($0) steps=1" }
    let text = render(lines, maxLines: 2)
    XCTAssertTrue(text.hasSuffix("truncated=3\nevt=focus pid=4 steps=1\nevt=focus pid=5 steps=1\n"))
  }

  func testNoMarkerWhenAllLinesFit() {
    XCTAssertFalse(render(["evt=focus pid=1 steps=1"]).contains("truncated="))
  }

  func testByteLimitCutsOldestAndTextStaysInBudget() {
    let lines = (100...199).map { "evt=focus pid=\($0) steps=1" }
    let base = render([], maxBytes: 1_000_000).utf8.count
    let budget = base + 32 + 2 * ("evt=focus pid=100 steps=1".utf8.count + 1)
    let text = render(lines, maxBytes: budget)
    XCTAssertLessThanOrEqual(text.utf8.count, budget)
    XCTAssertTrue(text.contains("truncated=98\n"))
    XCTAssertTrue(text.hasSuffix("pid=198 steps=1\nevt=focus pid=199 steps=1\n"))
  }

  func testDefaultLimitsAre2000LinesAnd256KB() {
    XCTAssertEqual(DiagnosticsReport.maxLines, 2000)
    XCTAssertEqual(DiagnosticsReport.maxBytes, 262_144)
  }

  func testHugeFactNeverBreaksTheDefaultLimit() {
    var big = facts
    big.version = String(repeating: "v", count: 300 * 1024)
    big.eventTap = String(repeating: "é", count: 300 * 1024)
    let lines = (0..<5000).map { "evt=focus pid=\($0) steps=1" }
    let text = DiagnosticsReport.render(facts: big, summary: DiagnosticsSummary(), lines: lines)
    XCTAssertLessThanOrEqual(text.utf8.count, DiagnosticsReport.maxBytes)
  }

  func testTinyBudgetNeverExceedsMaxBytes() {
    let lines = (0..<50).map { "evt=focus pid=\($0) steps=1" }
    for budget in [0, 10, 100, 400, 700] {
      XCTAssertLessThanOrEqual(render(lines, maxBytes: budget).utf8.count, budget)
    }
  }
}
