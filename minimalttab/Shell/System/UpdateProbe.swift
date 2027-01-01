#if DEBUG
  import AppKit
  import Foundation

  /// Debug only (`--probe-update`). Asks the feed for an update without any UI, prints the
  /// telemetry lines (and logs them), and returns the exit code. The e2e scenario `update` uses it.
  @MainActor
  enum UpdateProbe {
    nonisolated static let okExitCode: Int32 = 0
    nonisolated static let failedExitCode: Int32 = 1
    nonisolated static let disabledExitCode: Int32 = 2
    nonisolated static let timeoutExitCode: Int32 = 124

    private final class Outcome: @unchecked Sendable {
      private let lock = NSLock()
      private var code: Int32?

      var value: Int32? {
        lock.lock()
        defer { lock.unlock() }
        return code
      }

      /// The first outcome counts.
      func set(_ new: Int32) {
        lock.lock()
        defer { lock.unlock() }
        if code == nil { code = new }
      }
    }

    static func run(timeoutSeconds: Double = 30) -> Int32 {
      // Sparkle expects an application object. `.prohibited` shows no Dock icon and no window.
      NSApplication.shared.setActivationPolicy(.prohibited)
      let outcome = Outcome()
      let live = TelemetrySink.osLog
      let sink = TelemetrySink(
        event: { event in
          print(event.message)
          fflush(stdout)
          live.event(event)
          switch event {
          case .updateFound, .updateNone: outcome.set(okExitCode)
          case .updateFailed: outcome.set(failedExitCode)
          case .updateDisabled: outcome.set(disabledExitCode)
          default: break
          }
        },
        interval: live.interval)
      let updater = Updater(sink: sink)
      updater.probe()
      let deadline = Date().addingTimeInterval(timeoutSeconds)
      while outcome.value == nil && Date() < deadline {
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
      }
      return outcome.value ?? timeoutExitCode
    }

    /// Writes `text` to the file named after `flag` on the command line (the `run_as_app` protocol).
    static func write(_ text: String, forFlag flag: String, in arguments: [String]) {
      guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return }
      try? text.write(toFile: arguments[index + 1], atomically: true, encoding: .utf8)
    }
  }
#endif
