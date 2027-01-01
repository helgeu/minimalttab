import Foundation
import XCTest

@testable import minimalttab

final class DiagnosticsReportLimitTests: XCTestCase {
  private let facts = DiagnosticsFacts(
    version: "1.2.0", build: "42", macOS: "27.3.1", uptimeSeconds: 90,
    accessibilityAllowed: true, eventTap: "active")

  private func render(_ lines: [String], maxLines: Int = 2000, maxBytes: Int = 256 * 1024)
    -> String
  {
    DiagnosticsReport.render(
      facts: facts, summary: DiagnosticsSummary(), lines: lines, maxLines: maxLines,
      maxBytes: maxBytes)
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
