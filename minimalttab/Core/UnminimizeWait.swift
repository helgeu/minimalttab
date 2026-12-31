/// Decides how the worker waits for a window to leave the minimized state.
/// The shell reads the state, asks here, and waits on the AX notification.
enum UnminimizeWait {
  /// Upper bound of the whole wait. It equals the old poll: 25 x 20 ms.
  static let timeoutMilliseconds = 500

  /// Without a notification the wait re-reads the state at this interval.
  static let sliceMilliseconds = 50

  enum Decision: Equatable {
    case done
    case timedOut
    /// Wait for the notification, at most this long, then read the state again.
    case wait(milliseconds: Int)
  }

  /// `minimized` is the last read of the attribute. A failed read (nil) ends the wait.
  /// Without a deminiaturize subscription no notification comes, so the wait is
  /// cut into slices of `sliceMilliseconds`.
  static func decide(
    minimized: Bool?, elapsedMilliseconds: Int, subscribed: Bool = true
  ) -> Decision {
    guard minimized == true else { return .done }
    let remaining = timeoutMilliseconds - elapsedMilliseconds
    guard remaining > 0 else { return .timedOut }
    return .wait(milliseconds: subscribed ? remaining : min(remaining, sliceMilliseconds))
  }

  /// Takes signals until none is left. Returns how many it took.
  /// `tryConsume` returns true when it took one signal.
  @discardableResult
  static func drain(_ tryConsume: () -> Bool) -> Int {
    var count = 0
    while tryConsume() { count += 1 }
    return count
  }

  /// The order of the unminimize step: drop stale signals first, so an old
  /// notification cannot end the wait early; then unminimize; then wait.
  static func run(drain: () -> Void, unminimize: () -> Void, wait: () -> Void) {
    drain()
    unminimize()
    wait()
  }
}
