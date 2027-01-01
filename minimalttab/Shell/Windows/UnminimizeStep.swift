import Foundation

/// The effects of the unminimize step of a focus plan. `AppWorker` passes the AX calls and
/// the semaphore of its queue. Tests pass fakes, so they run the real wiring of
/// `UnminimizeStep` without an app.
struct UnminimizePorts {
  /// Takes one stale deminiaturize signal. True when it took one.
  var takeSignal: () -> Bool
  /// Sets `AXMinimized` of the window to false.
  var unminimize: () -> Void
  /// Reads `AXMinimized`. Nil when the read fails.
  var readMinimized: () -> Bool?
  /// Waits for a deminiaturize signal, at most this long.
  var waitForSignal: (_ milliseconds: Int) -> Void
  var nowMilliseconds: () -> Int
}

struct UnminimizeResult: Equatable {
  var outcome: UnminimizeOutcome
  /// Time of the wait, from the end of the unminimize call.
  var milliseconds: Int
}

enum UnminimizeStep {
  /// Drains stale signals, unminimizes, then waits until the window is not minimized.
  /// `subscribed` is false when the app gave no deminiaturize subscription (for example
  /// Finder, AX error -25207). Then no signal comes and the wait reads in short slices.
  static func run(_ ports: UnminimizePorts, subscribed: Bool) -> UnminimizeResult {
    var result = UnminimizeResult(outcome: .done, milliseconds: 0)
    UnminimizeWait.run(
      drain: { UnminimizeWait.drain(ports.takeSignal) },
      unminimize: { ports.unminimize() },
      wait: { result = waitUntilNotMinimized(ports, subscribed: subscribed) })
    return result
  }

  /// Each wake-up reads the state again, so a signal that came early or for another
  /// window does no harm.
  private static func waitUntilNotMinimized(
    _ ports: UnminimizePorts, subscribed: Bool
  ) -> UnminimizeResult {
    let start = ports.nowMilliseconds()
    while true {
      let elapsed = ports.nowMilliseconds() - start
      switch UnminimizeWait.decide(
        minimized: ports.readMinimized(), elapsedMilliseconds: elapsed, subscribed: subscribed)
      {
      case .done:
        return UnminimizeResult(outcome: .done, milliseconds: elapsed)
      case .timedOut:
        return UnminimizeResult(outcome: .timedOut, milliseconds: elapsed)
      case .wait(let milliseconds):
        ports.waitForSignal(milliseconds)
      }
    }
  }
}
