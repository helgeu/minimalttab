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
    XCTAssertTrue(text.contains("evt=ax.read pid=3 app=Safari windows=1 ms=4"))
    XCTAssertTrue(text.contains("evt=focus pid=2 steps=1"))
  }

  func testAttributeFailureLineKeepsItsAttrField() {
    let line = "evt=ax.attr.failed pid=7 app=Safari window=5 attr=minimized code=-25204 count=2"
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
