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
  static let osLog: TelemetrySink = {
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
    case .notice: .default
    case .error: .error
    }
  }
}
