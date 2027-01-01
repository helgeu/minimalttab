import Foundation

@testable import minimalttab

extension TelemetrySink {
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
