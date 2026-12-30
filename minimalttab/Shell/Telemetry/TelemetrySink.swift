import Foundation
import os

/// Ends one interval. Call it once. An outcome goes into the end signpost.
struct IntervalHandle: Sendable {
  let finish: @Sendable (SwitchOutcome?) -> Void

  func end(_ outcome: SwitchOutcome? = nil) { finish(outcome) }
}

/// The neutral telemetry interface. Only decorators and the composition root use it.
struct TelemetrySink: Sendable {
  var event: @Sendable (TelemetryEvent) -> Void
  var interval: @Sendable (IntervalName) -> IntervalHandle
}

extension TelemetrySink {
  static let subsystem = "io.github.helgeu.minimalttab"

  /// The live sink. It logs the pre-built line with `privacy: .public`: without it,
  /// `log show` prints `<private>` for the whole line.
  static let os: TelemetrySink = {
    let loggers = LoggerCache()
    let signposter = OSSignposter(subsystem: subsystem, category: "PointsOfInterest")
    return TelemetrySink(
      event: { event in
        let message = event.message
        loggers.logger(for: event.category).log(
          level: event.level.osLevel, "\(message, privacy: .public)")
      },
      interval: { name in
        let id = signposter.makeSignpostID()
        let state = signposter.beginInterval(
          "interval", id: id, "\(name.rawValue, privacy: .public)")
        return IntervalHandle { outcome in
          signposter.endInterval(
            "interval", state, "\(outcome?.rawValue ?? "none", privacy: .public)")
        }
      })
  }()

  /// A test sink. `Recorder.events` holds what it saw.
  final class Recorder: @unchecked Sendable {
    private let lock = NSLock()
    private var storedEvents: [TelemetryEvent] = []
    private var storedMessages: [String] = []
    private var storedIntervals: [String] = []

    var events: [TelemetryEvent] { locked { storedEvents } }
    var messages: [String] { locked { storedMessages } }
    /// `begin <name>` and `end <name>`, in order.
    var intervals: [String] { locked { storedIntervals } }

    func record(_ event: TelemetryEvent) {
      locked {
        storedEvents.append(event)
        storedMessages.append(event.message)
      }
    }

    func record(interval line: String) { locked { storedIntervals.append(line) } }

    private func locked<T>(_ body: () -> T) -> T {
      lock.lock()
      defer { lock.unlock() }
      return body()
    }
  }

  static func recording(into recorder: Recorder) -> TelemetrySink {
    TelemetrySink(
      event: { recorder.record($0) },
      interval: { name in
        recorder.record(interval: "begin \(name.rawValue)")
        return IntervalHandle { outcome in
          let suffix = outcome.map { " outcome=\($0.rawValue)" } ?? ""
          recorder.record(interval: "end \(name.rawValue)\(suffix)")
        }
      })
  }
}

private final class LoggerCache: @unchecked Sendable {
  private let lock = NSLock()
  private var loggers: [String: Logger] = [:]

  func logger(for category: String) -> Logger {
    lock.lock()
    defer { lock.unlock() }
    if let found = loggers[category] { return found }
    let made = Logger(subsystem: TelemetrySink.subsystem, category: category)
    loggers[category] = made
    return made
  }
}

extension TelemetryLevel {
  fileprivate var osLevel: OSLogType {
    switch self {
    case .debug: .debug
    case .info: .info
    case .notice: .default
    case .error: .error
    }
  }
}
