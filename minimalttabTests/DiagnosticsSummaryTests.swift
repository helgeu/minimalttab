import Foundation
import XCTest

@testable import minimalttab

final class DiagnosticsSummaryTests: XCTestCase {
  private func record(_ line: String, at seconds: TimeInterval = 0) -> TelemetryRecord {
    TelemetryRecord.parse(message: line, date: Date(timeIntervalSince1970: seconds))!
  }

  private func ms(_ values: [Int]) -> [Duration] { values.map { .milliseconds($0) } }

  func testFoldCountsEachCounterFamily() {
    let summary = DiagnosticsSummary.fold([
      record("evt=tap.disabled reason=timeout"),
      record("evt=tap.disabled reason=timeout"),
      record("evt=tap.disabled reason=user_input"),
      record("evt=ax.read.failed pid=1 app=A code=-25204 attempt=1"),
      record("evt=ax.read.failed pid=1 app=A code=-25204 attempt=2"),
      record("evt=ax.subscribe.failed pid=1 notification=x code=-25205"),
      record("evt=ax.unresponsive pid=1 code=-25204"),
      record("evt=panel.shown raw=3 listed=3 step=1 visible=3"),
    ])
    XCTAssertEqual(summary.counts[.tapDisabled(reason: "timeout")], 2)
    XCTAssertEqual(summary.counts[.tapDisabled(reason: "user_input")], 1)
    XCTAssertEqual(summary.counts[.axReadFailed(code: "-25204")], 2)
    XCTAssertEqual(summary.counts[.axSubscribeFailed(code: "-25205")], 1)
    XCTAssertEqual(summary.counts[.axUnresponsive], 1)
    XCTAssertEqual(summary.counts[.panelShown], 1)
  }

  func testFoldIgnoresDebugAndUnknownNames() {
    let summary = DiagnosticsSummary.fold([
      record("evt=cache.change total=4"),
      record("evt=focus.observed pid=1"),
      record("evt=app.started version=1 build=2 macos=14"),
    ])
    XCTAssertTrue(summary.counts.isEmpty)
    XCTAssertTrue(summary.switchDurations.isEmpty)
  }

  func testFoldUsesSwitchEndOnlyWithOutcomeShown() {
    let summary = DiagnosticsSummary.fold([
      record("evt=switch.end outcome=shown ms=40"),
      record("evt=switch.end outcome=cancelled ms=5"),
      record("evt=switch.end outcome=superseded ms=6"),
      record("evt=switch.end ms=7"),
    ])
    XCTAssertEqual(summary.switchDurations, ms([40]))
  }

  func testMissingOrBadMsGivesNoSample() {
    let summary = DiagnosticsSummary.fold([
      record("evt=switch.end outcome=shown"),
      record("evt=switch.end outcome=shown ms=abc"),
      record("evt=switch.end outcome=shown ms=-3"),
      record("evt=switch.end outcome=shown ms=1.5"),
      record("evt=ax.read pid=1 app=A windows=2"),
      record("evt=ax.read pid=1 app=A windows=2 ms=x"),
      record("evt=ax.read pid=1 app=A windows=2 ms=12"),
    ])
    XCTAssertTrue(summary.switchDurations.isEmpty)
    XCTAssertEqual(summary.axReadDurations, ms([12]))
  }

  func testIntervalKindRecordsAreIgnored() {
    let line = "evt=tap.disabled reason=timeout"
    let begin = TelemetryRecord.parse(message: line, kind: .intervalBegin)!
    XCTAssertTrue(DiagnosticsSummary.fold([begin]).counts.isEmpty)
  }

  func testWindowIsFirstAndLastRecordTime() {
    let summary = DiagnosticsSummary.fold([
      record("evt=panel.shown raw=1 listed=1 step=1 visible=1", at: 50),
      record("evt=panel.shown raw=1 listed=1 step=1 visible=1", at: 10),
      record("evt=panel.shown raw=1 listed=1 step=1 visible=1", at: 30),
    ])
    XCTAssertEqual(
      summary.window, Date(timeIntervalSince1970: 10)...Date(timeIntervalSince1970: 50))
    XCTAssertNil(DiagnosticsSummary.fold([]).window)
  }

  func testPercentileWithNoSamples() {
    XCTAssertNil(percentile(0.5, of: []))
  }

  func testPercentileWithOneSample() {
    XCTAssertEqual(percentile(0.5, of: ms([7])), .milliseconds(7))
    XCTAssertEqual(percentile(0.95, of: ms([7])), .milliseconds(7))
  }

  func testPercentileWithTwoSamples() {
    XCTAssertEqual(percentile(0.5, of: ms([1, 2])), .milliseconds(1))
    XCTAssertEqual(percentile(0.95, of: ms([1, 2])), .milliseconds(2))
  }

  func testPercentileWithTwentySamples() {
    let sorted = ms(Array(1...20))
    XCTAssertEqual(percentile(0.95, of: sorted), .milliseconds(19))
    XCTAssertEqual(percentile(0.5, of: sorted), .milliseconds(10))
  }

  func testPercentileIgnoresFloatingPointNoise() {
    // 0.55 * 100 is 55.00000000000001 in Double; the rank must stay 55.
    XCTAssertEqual(percentile(0.55, of: ms(Array(1...100))), .milliseconds(55))
  }

  func testPercentileClampsAtZeroAndOne() {
    let sorted = ms([3, 5, 9])
    XCTAssertEqual(percentile(0, of: sorted), .milliseconds(3))
    XCTAssertEqual(percentile(1, of: sorted), .milliseconds(9))
    XCTAssertEqual(percentile(-1, of: sorted), .milliseconds(3))
    XCTAssertEqual(percentile(2, of: sorted), .milliseconds(9))
  }

  func testOpenMetricsFixedText() {
    var lines = (1...20).map { "evt=switch.end outcome=shown ms=\($0 * 10)" }
    lines += [
      "evt=ax.read pid=1 app=A windows=1 ms=5",
      "evt=tap.disabled reason=timeout",
      "evt=tap.disabled reason=timeout",
      "evt=ax.read.failed pid=1 app=A code=-25204 attempt=1",
      "evt=ax.unresponsive pid=1 code=-25204",
      "evt=panel.shown raw=1 listed=1 step=1 visible=1",
    ]
    let text = OpenMetrics.render(DiagnosticsSummary.fold(lines.map { record($0) }))
    let expected = """
      # TYPE minimalttab_switch_panel_seconds summary
      # UNIT minimalttab_switch_panel_seconds seconds
      minimalttab_switch_panel_seconds{quantile="0.5"} 0.1
      minimalttab_switch_panel_seconds{quantile="0.95"} 0.19
      minimalttab_switch_panel_seconds_count 20
      minimalttab_switch_panel_seconds_sum 2.1
      # TYPE minimalttab_ax_read_seconds summary
      # UNIT minimalttab_ax_read_seconds seconds
      minimalttab_ax_read_seconds{quantile="0.5"} 0.005
      minimalttab_ax_read_seconds{quantile="0.95"} 0.005
      minimalttab_ax_read_seconds_count 1
      minimalttab_ax_read_seconds_sum 0.005
      # TYPE minimalttab_event_tap_disabled counter
      minimalttab_event_tap_disabled_total{reason="timeout"} 2
      # TYPE minimalttab_ax_read_failures counter
      minimalttab_ax_read_failures_total{code="-25204"} 1
      # TYPE minimalttab_ax_subscribe_failures counter
      # TYPE minimalttab_ax_unresponsive counter
      minimalttab_ax_unresponsive_total 1
      # TYPE minimalttab_panel_shown counter
      minimalttab_panel_shown_total 1
      # EOF

      """
    XCTAssertEqual(text, expected)
  }

  func testOpenMetricsEmptySummary() {
    let text = OpenMetrics.render(DiagnosticsSummary.fold([]))
    XCTAssertTrue(text.hasSuffix("# EOF\n"))
    XCTAssertTrue(text.contains("minimalttab_switch_panel_seconds_count 0\n"))
    XCTAssertFalse(text.contains("quantile"))
    XCTAssertTrue(text.contains("minimalttab_panel_shown_total 0\n"))
  }

  func testOpenMetricsEscapesLabelValues() {
    let one = DiagnosticsSummary(counts: [.tapDisabled(reason: "a\"b\\c"): 1])
    XCTAssertTrue(OpenMetrics.render(one).contains(#"{reason="a\"b\\c"} 1"#))
  }

  func testPercentileIsTotalForNonFiniteAndHugeP() {
    let sorted = ms([3, 5, 9])
    XCTAssertEqual(percentile(.nan, of: sorted), .milliseconds(3))
    XCTAssertEqual(percentile(.infinity, of: sorted), .milliseconds(9))
    XCTAssertEqual(percentile(-.infinity, of: sorted), .milliseconds(3))
    XCTAssertEqual(percentile(.greatestFiniteMagnitude, of: sorted), .milliseconds(9))
    XCTAssertEqual(percentile(-.greatestFiniteMagnitude, of: sorted), .milliseconds(3))
    XCTAssertNil(percentile(.nan, of: []))
  }

  func testOpenMetricsEscapesNewlineInLabelValue() {
    let one = DiagnosticsSummary(counts: [.axReadFailed(code: "a\n# EOF\"b"): 1])
    let text = OpenMetrics.render(one)
    XCTAssertTrue(text.contains(#"{code="a\n# EOF\"b"} 1"#))
    XCTAssertEqual(text.components(separatedBy: "\n").filter { $0 == "# EOF" }.count, 1)
  }

  func testRealFormatterLinesLeakNoTitleOrNotificationName() {
    let app = RunningAppRecord(pid: 1, displayName: "Secret \"Doc\" \\ x")
    let events: [TelemetryEvent] = [
      .axRead(pid: Pid(1), app: AppName(app), windows: Count(2), duration: Milliseconds(41)),
      .axReadFailed(pid: Pid(1), app: AppName(app), code: AXCode(-25204), attempt: Attempt(1)),
      .axSubscribeFailed(pid: Pid(1), notification: .titleChanged, code: AXCode(-25205)),
      .axUnresponsive(pid: Pid(1), code: AXCode(-25204)),
      .tapDisabled(reason: .userInput),
      .panelShown(raw: Count(3), listed: Count(3), step: 1, visible: Count(3)),
      .switchEnd(outcome: .shown, duration: Milliseconds(7)),
    ]
    let records = events.map { record($0.message) }
    let summary = DiagnosticsSummary.fold(records)
    XCTAssertEqual(summary.counts[.axReadFailed(code: "-25204")], 1)
    XCTAssertEqual(summary.counts[.axSubscribeFailed(code: "-25205")], 1)
    XCTAssertEqual(summary.counts[.tapDisabled(reason: "user_input")], 1)
    XCTAssertEqual(summary.axReadDurations, ms([41]))
    XCTAssertEqual(summary.switchDurations, ms([7]))
    let text = OpenMetrics.render(summary)
    for leak in ["Secret", "Doc", "title_changed", "window"] {
      XCTAssertFalse(text.contains(leak), leak)
    }
  }
}
