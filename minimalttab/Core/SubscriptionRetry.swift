/// Tracks which AX notifications still need a subscribe call. A busy app answers
/// "cannot complete" (-25204) or "failure" (-25200); the subscription may not exist,
/// so the worker must try again. Other codes are final.
struct SubscriptionRetry: Equatable, Sendable {
  /// 0 is success. -25209 is `kAXErrorNotificationAlreadyRegistered`: the subscription exists.
  static let succeeded: Set<Int32> = [0, -25209]
  /// -25204 is `kAXErrorCannotComplete`. -25200 is `kAXErrorFailure`.
  static let retryable: Set<Int32> = [-25204, -25200]
  /// Retries stop after this many rounds for one app.
  static let maxRounds = 8

  private(set) var pending: [String]

  init(pending: [String]) {
    self.pending = pending
  }

  var isComplete: Bool { pending.isEmpty }

  /// Keeps the name pending only when the code is retryable.
  mutating func record(_ name: String, code: Int32) {
    if Self.retryable.contains(code) { return }
    pending.removeAll { $0 == name }
  }
}
