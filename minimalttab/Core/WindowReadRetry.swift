/// A window with no role is not switchable, so a failed role read drops the window
/// from the cache. A busy app can fail one read (-25204) although the window is fine.
/// The worker must read again and must not deliver the incomplete list (mtt-zp3.77).
enum WindowReadRetry {
  /// Reads of the same window list stop after this many incomplete rounds in a row.
  static let maxRounds = 5

  /// `code` is the AX error of the role read; 0 is success.
  static func isTransient(code: Int32) -> Bool {
    SubscriptionRetry.retryable.contains(code)
  }

  /// True when the worker should read the list again instead of delivering it.
  static func shouldRetry(roleCodes: [Int32], round: Int) -> Bool {
    round < maxRounds && roleCodes.contains(where: isTransient)
  }
}
