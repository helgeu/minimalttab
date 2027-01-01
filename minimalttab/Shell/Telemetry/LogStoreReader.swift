import Foundation
import OSLog

/// One entry of the log store as plain values. It is the port between `OSLogStore` and the reader.
struct LogEntryValue: Sendable, Equatable {
  var date: Date
  var subsystem: String
  var level: TelemetryLevel
  var message: String
}

/// A telemetry line that was read back from the log: the parsed record, its level and its text.
struct LogLine: Sendable, Equatable {
  var record: TelemetryRecord
  var level: TelemetryLevel
  var message: String
}

/// Reads the telemetry lines of this process from the unified log. The read runs on a utility
/// queue, never on the main actor: `OSLogStore` queries block.
///
/// `OSLogStore(scope: .currentProcessIdentifier)` returns no signposts (`docs/plans/diagnostics.md`),
/// so the reader keeps only log entries of the app subsystem whose text is an `evt=` line.
struct LogStoreReader: Sendable {
  /// Returns the entries at or after `since`, oldest first.
  var entries: @Sendable (_ since: Date) throws -> [LogEntryValue]

  func read(since: Date) async throws -> [LogLine] {
    let entries = entries
    return try await withCheckedThrowingContinuation { continuation in
      DispatchQueue.global(qos: .utility).async {
        continuation.resume(
          with: Result { try Self.lines(from: entries(since), subsystem: TelemetrySink.subsystem) })
      }
    }
  }

  /// Keeps entries of `subsystem` whose message parses as an `evt=` line.
  static func lines(from entries: [LogEntryValue], subsystem: String) -> [LogLine] {
    entries.compactMap { entry in
      guard entry.subsystem == subsystem,
        let record = TelemetryRecord.parse(message: entry.message, date: entry.date)
      else { return nil }
      return LogLine(record: record, level: entry.level, message: entry.message)
    }
  }

  static func level(of level: OSLogEntryLog.Level) -> TelemetryLevel {
    switch level {
    case .notice: .notice
    case .error, .fault: .error
    default: .debug
    }
  }

  /// The store of this process.
  static let live = LogStoreReader { since in
    let store = try OSLogStore(scope: .currentProcessIdentifier)
    let predicate = NSPredicate(format: "subsystem == %@", TelemetrySink.subsystem)
    return try store.getEntries(at: store.position(date: since), matching: predicate)
      .compactMap { entry in
        guard let log = entry as? OSLogEntryLog else { return nil }
        return LogEntryValue(
          date: log.date, subsystem: log.subsystem, level: level(of: log.level),
          message: log.composedMessage)
      }
  }
}

extension [LogLine] {
  var records: [TelemetryRecord] { map(\.record) }

  /// The records of the lines as the report prints them (`DiagnosticsReport.sanitize`): a value
  /// that does not fit its field shape is `<redacted>`. The metrics fold must use these, not
  /// `records`, so a label value of `reason` or `code` cannot skip the redaction.
  var sanitizedRecords: [TelemetryRecord] {
    compactMap { line in
      DiagnosticsReport.sanitize(line.message).flatMap {
        TelemetryRecord.parse(message: $0, date: line.record.date, kind: line.record.kind)
      }
    }
  }

  /// The text of lines at notice level or higher, for the Copy Diagnostics report.
  var reportLines: [String] {
    filter { $0.level != .debug }.map(\.message)
  }
}
