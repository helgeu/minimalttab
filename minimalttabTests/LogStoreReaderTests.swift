import Foundation
import OSLog
import XCTest

@testable import minimalttab

final class LogStoreReaderTests: XCTestCase {
  private let subsystem = TelemetrySink.subsystem
  private let base = Date(timeIntervalSince1970: 1_000)

  private func entry(
    _ message: String, subsystem: String? = nil, level: TelemetryLevel = .notice,
    at offset: Double = 0
  ) -> LogEntryValue {
    LogEntryValue(
      date: base.addingTimeInterval(offset), subsystem: subsystem ?? self.subsystem, level: level,
      message: message)
  }

  func testKeepsOnlyOurSubsystemAndEvtLines() {
    let lines = LogStoreReader.lines(
      from: [
        entry("evt=panel.shown raw=3 listed=3 step=1 visible=3"),
        entry("evt=panel.shown raw=9 listed=9 step=1 visible=9", subsystem: "com.apple.other"),
        entry("activating connection: name=com.apple.OSLogService"),
        entry("evt=switch.end outcome=shown ms=41", at: 2),
      ], subsystem: subsystem)
    XCTAssertEqual(lines.map(\.record.name), ["panel.shown", "switch.end"])
    XCTAssertEqual(lines[1].record.date, base.addingTimeInterval(2))
    XCTAssertEqual(lines[1].record.fields["ms"], "41")
  }

  func testKeepsTheLevelAndTheText() {
    let lines = LogStoreReader.lines(
      from: [entry("evt=tap.disabled reason=timeout", level: .error)], subsystem: subsystem)
    XCTAssertEqual(lines.first?.level, .error)
    XCTAssertEqual(lines.first?.message, "evt=tap.disabled reason=timeout")
  }

  func testReportLinesDropDebugLevel() {
    let lines = LogStoreReader.lines(
      from: [
        entry("evt=cache.gap pid=1", level: .debug),
        entry("evt=panel.shown raw=1 listed=1 step=1 visible=1", level: .notice),
        entry("evt=tap.disabled reason=timeout", level: .error),
      ], subsystem: subsystem)
    XCTAssertEqual(lines.count, 3)
    XCTAssertEqual(
      lines.reportLines,
      ["evt=panel.shown raw=1 listed=1 step=1 visible=1", "evt=tap.disabled reason=timeout"])
    XCTAssertEqual(lines.records.count, 3)
  }

  func testMapsOSLogLevels() {
    XCTAssertEqual(LogStoreReader.level(of: .undefined), .debug)
    XCTAssertEqual(LogStoreReader.level(of: .debug), .debug)
    XCTAssertEqual(LogStoreReader.level(of: .info), .debug)
    XCTAssertEqual(LogStoreReader.level(of: .notice), .notice)
    XCTAssertEqual(LogStoreReader.level(of: .error), .error)
    XCTAssertEqual(LogStoreReader.level(of: .fault), .error)
  }

  func testReadPassesSinceToThePortAndFiltersOffTheMainThread() async throws {
    let seen = Seen()
    let reader = LogStoreReader { since in
      seen.record(since: since, onMain: Thread.isMainThread)
      return [
        LogEntryValue(
          date: since, subsystem: TelemetrySink.subsystem, level: .notice,
          message: "evt=panel.shown raw=1 listed=1 step=1 visible=1"),
        LogEntryValue(
          date: since, subsystem: "other", level: .notice, message: "evt=panel.shown raw=1"),
      ]
    }
    let since = Date(timeIntervalSince1970: 5)
    let lines = try await reader.read(since: since)
    XCTAssertEqual(lines.count, 1)
    XCTAssertEqual(seen.since, since)
    XCTAssertEqual(seen.onMain, false)
  }

  func testReadRethrowsThePortError() async {
    struct Failure: Error {}
    let reader = LogStoreReader { _ in throw Failure() }
    do {
      _ = try await reader.read(since: base)
      XCTFail("expected an error")
    } catch {
      XCTAssertTrue(error is Failure)
    }
  }

  func testFoldOfReadLinesCountsPanelAndSwitch() {
    let lines = LogStoreReader.lines(
      from: [
        entry("evt=panel.shown raw=1 listed=1 step=1 visible=1"),
        entry("evt=switch.end outcome=shown ms=41", at: 1),
      ], subsystem: subsystem)
    let text = DiagnosticsReport.render(
      facts: DiagnosticsFacts(
        version: "1", build: "1", macOS: "27.0.0", uptimeSeconds: 1, accessibilityAllowed: true,
        eventTap: "active"),
      summary: DiagnosticsSummary.fold(lines.sanitizedRecords), lines: lines.reportLines)
    XCTAssertTrue(text.contains("minimalttab_panel_shown_total 1\n"))
    XCTAssertTrue(text.contains("minimalttab_switch_panel_seconds_count 1\n"))
  }
}

private final class Seen: @unchecked Sendable {
  private let lock = NSLock()
  private var storedSince: Date?
  private var storedOnMain: Bool?

  var since: Date? { lock.withLock { storedSince } }
  var onMain: Bool? { lock.withLock { storedOnMain } }

  func record(since: Date, onMain: Bool) {
    lock.withLock {
      storedSince = since
      storedOnMain = onMain
    }
  }
}
