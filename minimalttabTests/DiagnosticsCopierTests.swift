import Foundation
import XCTest

@testable import minimalttab

@MainActor
final class DiagnosticsCopierTests: XCTestCase {
  private let now = Date(timeIntervalSince1970: 10_000)
  private let facts = DiagnosticsFacts(
    version: "1.2.0", build: "42", macOS: "27.3.1", uptimeSeconds: 90,
    accessibilityAllowed: true, eventTap: "active")

  private nonisolated static func entry(_ message: String, level: TelemetryLevel = .notice)
    -> LogEntryValue
  {
    LogEntryValue(
      date: Date(timeIntervalSince1970: 10_000), subsystem: TelemetrySink.subsystem, level: level,
      message: message)
  }

  private struct ReadFailure: Error {}

  private final class Box: @unchecked Sendable {
    let lock = NSLock()
    var since: Date?
    var reads = 0
    var copied: [String] = []
  }

  private func copier(
    entries: @escaping @Sendable () throws -> [LogEntryValue], box: Box,
    gate: DispatchSemaphore? = nil
  ) -> DiagnosticsCopier {
    DiagnosticsCopier(
      reader: LogStoreReader { since in
        box.lock.withLock {
          box.since = since
          box.reads += 1
        }
        _ = gate?.wait(timeout: .now() + 3)
        return try entries()
      },
      facts: { [facts] in facts }, pasteboard: { box.copied.append($0) }, now: { [now] in now })
  }

  func testCopiesTheReportWithHeaderMetricsAndNoticeLines() async {
    let box = Box()
    let copier = copier(
      entries: {
        [
          Self.entry("evt=panel.shown raw=3 listed=3 step=1 visible=3"),
          Self.entry("evt=cache.gap pid=1", level: .debug),
          Self.entry("evt=tap.disabled reason=timeout", level: .error),
          Self.entry("not a telemetry line"),
        ]
      }, box: box)
    let outcome = await copier.copy()
    XCTAssertEqual(outcome, .copied)
    let text = box.copied.first ?? ""
    XCTAssertEqual(box.copied.count, 1)
    XCTAssertTrue(text.hasPrefix("MinimAltTab diagnostics\nversion=1.2.0 build=42"))
    XCTAssertTrue(text.contains("minimalttab_panel_shown_total 1"))
    XCTAssertTrue(text.contains("# EOF\n"))
    XCTAssertTrue(text.contains("evt=panel.shown raw=3 listed=3 step=1 visible=3\n"))
    XCTAssertTrue(text.contains("evt=tap.disabled reason=timeout\n"))
    XCTAssertFalse(text.contains("cache.gap"))
    XCTAssertFalse(text.contains("not a telemetry line"))
  }

  func testMetricLabelsOfHostileReasonAndCodeAreRedacted() async {
    let bidi = String(UnicodeScalar(0x202E)!)
    let atSign = String(UnicodeScalar(0x40)!)
    let box = Box()
    let copier = copier(
      entries: {
        [
          Self.entry("evt=tap.disabled reason=Acme_Payroll\(bidi)", level: .error),
          Self.entry("evt=tap.disabled reason=timeout", level: .error),
          Self.entry("evt=ax.read.failed pid=1 code=Acme_Payroll attempt=1"),
          Self.entry("evt=ax.read.failed pid=1 code=jane\(atSign)example.com attempt=1"),
          Self.entry("evt=ax.subscribe.failed pid=1 notification=title_changed code=Secret\(bidi)"),
        ]
      }, box: box)
    let outcome = await copier.copy()
    XCTAssertEqual(outcome, .copied)
    let text = box.copied.first ?? ""
    for forbidden in ["Acme", "Payroll", "jane", "example", "Secret", bidi] {
      XCTAssertFalse(text.contains(forbidden), forbidden)
    }
    XCTAssertTrue(text.contains("minimalttab_event_tap_disabled_total{reason=\"timeout\"} 1"))
    XCTAssertTrue(text.contains("minimalttab_event_tap_disabled_total{reason=\"<redacted>\"} 1"))
    XCTAssertTrue(text.contains("minimalttab_ax_read_failures_total{code=\"<redacted>\"} 2"))
    XCTAssertTrue(text.contains("minimalttab_ax_subscribe_failures_total{code=\"<redacted>\"} 1"))
  }

  func testReadsTheLastFifteenMinutes() async {
    let box = Box()
    _ = await copier(entries: { [] }, box: box).copy()
    XCTAssertEqual(box.since, now.addingTimeInterval(-15 * 60))
  }

  func testWindowTitleFieldNeverReachesThePasteboard() async {
    let box = Box()
    let copier = copier(
      entries: {
        [Self.entry("evt=panel.shown raw=1 listed=1 step=1 visible=1 title=TITLE-CANARY")]
      },
      box: box)
    _ = await copier.copy()
    XCTAssertFalse((box.copied.first ?? "").contains("TITLE-CANARY"))
    XCTAssertEqual(box.copied.count, 1)
  }

  func testStateIsCopyingUntilTheReadEndsThenIdle() async throws {
    let box = Box()
    let gate = DispatchSemaphore(value: 0)
    let copier = copier(entries: { [] }, box: box, gate: gate)
    var states: [CopyDiagnosticsState] = []
    copier.onStateChange = { states.append($0) }
    XCTAssertEqual(copier.state, .idle)
    let task = Task { @MainActor in await copier.copy() }
    for _ in 0..<200 where copier.state != .copying { try await Task.sleep(for: .milliseconds(5)) }
    XCTAssertEqual(copier.state, .copying)
    XCTAssertTrue(box.copied.isEmpty)
    gate.signal()
    let outcome = await task.value
    XCTAssertEqual(outcome, .copied)
    XCTAssertEqual(copier.state, .idle)
    XCTAssertEqual(states, [.copying, .idle])
    XCTAssertEqual(box.copied.count, 1)
  }

  func testSecondCopyWhileBusyReadsAndWritesNothing() async throws {
    let box = Box()
    let gate = DispatchSemaphore(value: 0)
    let copier = copier(entries: { [] }, box: box, gate: gate)
    let first = Task { @MainActor in await copier.copy() }
    for _ in 0..<200 where copier.state != .copying { try await Task.sleep(for: .milliseconds(5)) }
    let second = await copier.copy()
    XCTAssertEqual(second, .busy)
    gate.signal()
    _ = await first.value
    XCTAssertEqual(box.reads, 1)
    XCTAssertEqual(box.copied.count, 1)
  }

  func testReadFailureLeavesThePasteboardAloneAndReturnsToIdle() async {
    let box = Box()
    let copier = copier(entries: { throw ReadFailure() }, box: box)
    let outcome = await copier.copy()
    XCTAssertEqual(outcome, .failed)
    XCTAssertEqual(copier.state, .idle)
    XCTAssertTrue(box.copied.isEmpty)
  }
}
