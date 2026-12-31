/// Decides how the worker waits for a window to leave the minimized state.
/// The shell reads the state, asks here, and waits on the AX notification.
enum UnminimizeWait {
  /// Upper bound of the whole wait. It equals the old poll: 25 x 20 ms.
  static let timeoutMilliseconds = 500

  enum Decision: Equatable {
    case done
    case timedOut
    /// Wait for the notification, at most this long, then read the state again.
    case wait(milliseconds: Int)
  }

  /// `minimized` is the last read of the attribute. A failed read (nil) ends the wait.
  static func decide(minimized: Bool?, elapsedMilliseconds: Int) -> Decision {
    guard minimized == true else { return .done }
    let remaining = timeoutMilliseconds - elapsedMilliseconds
    return remaining > 0 ? .wait(milliseconds: remaining) : .timedOut
  }
}
