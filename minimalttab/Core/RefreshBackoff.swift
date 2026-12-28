enum RefreshBackoff {
  static let firstDelayMilliseconds = 500
  static let maxDelayMilliseconds = 10_000
  /// After this many failed reads in a row, the app counts as unresponsive.
  static let unresponsiveThreshold = 5

  /// Delay before the next read: 0.5 s, 1 s, 2 s, ... capped at 10 s.
  static func delayMilliseconds(afterFailures failures: Int) -> Int {
    guard failures > 0 else { return firstDelayMilliseconds }
    let shift = min(failures - 1, 16)
    return min(firstDelayMilliseconds << shift, maxDelayMilliseconds)
  }
}
