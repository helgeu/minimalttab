/// Counts retry rounds of one delayed refresh chain. `limit` nil: no limit, and the
/// delay stays capped by `RefreshBackoff`. A round is used only by `consume()`, so a
/// request that the worker refuses does not burn the budget.
struct RetryRounds: Equatable, Sendable {
  let limit: Int?
  private(set) var rounds = 0

  init(limit: Int?) {
    self.limit = limit
  }

  /// The number of the next round, or nil when the budget is used up. It changes nothing.
  var upcoming: Int? {
    if let limit, rounds >= limit { return nil }
    return rounds + 1
  }

  /// Uses the upcoming round. Call it only when the retry is really scheduled.
  mutating func consume() {
    if upcoming != nil { rounds += 1 }
  }

  /// Call after a success, and when new work needs a fresh budget.
  mutating func reset() {
    rounds = 0
  }
}

/// The retry budget after a window read. A held-back window (no role yet) needs a role, so
/// that retry never stops. A window that only fails a title, minimized or subrole read keeps
/// its last good value. An app that fails such a read for good (code -25200) must not make
/// the worker read again every 10 s forever, so that retry stops after a few rounds. A
/// window that starts to fail, or a clean read, gives a fresh budget (mtt-jar.26).
struct ReadRetryBudget: Equatable, Sendable {
  /// 0.5 s, 1 s, 2 s, 4 s, 8 s, then 10 s each: about 45 s in all.
  static let maxAttributeRounds = 8

  private(set) var role = RetryRounds(limit: nil)
  private(set) var attribute = RetryRounds(limit: ReadRetryBudget.maxAttributeRounds)
  private var failingWindows: Set<UInt64> = []

  /// Call on every read, before `upcoming`.
  mutating func observe(_ resolution: RoleResolution) {
    if resolution.heldBack.isEmpty { role.reset() }
    let failing = Set(resolution.attributeFailed)
    if !failing.isSubset(of: failingWindows) { attribute.reset() }
    failingWindows = failing
  }

  /// The number of the next retry round, or nil when no retry is needed or the budget is used.
  func upcoming(for resolution: RoleResolution) -> Int? {
    if !resolution.heldBack.isEmpty { return role.upcoming }
    if !resolution.attributeFailed.isEmpty { return attribute.upcoming }
    return nil
  }

  /// Uses the upcoming round. Call it only when the retry is really scheduled.
  mutating func consume(for resolution: RoleResolution) {
    if !resolution.heldBack.isEmpty {
      role.consume()
    } else if !resolution.attributeFailed.isEmpty {
      attribute.consume()
    }
  }
}

/// The one pending delayed refresh of a worker. A new request replaces the pending one
/// only when it is due earlier, so a 0.5 s retry never waits behind a 10 s retry.
/// A timer that was replaced fires with an old generation and does nothing.
struct RefreshSlot: Equatable, Sendable {
  private(set) var dueMilliseconds: Int?
  private(set) var generation = 0

  /// The generation to start a timer for, or nil when a pending refresh is due as early.
  mutating func request(nowMilliseconds now: Int, delayMilliseconds delay: Int) -> Int? {
    let due = now + delay
    if let dueMilliseconds, dueMilliseconds <= due { return nil }
    dueMilliseconds = due
    generation += 1
    return generation
  }

  /// True when the timer of `generation` is the current one. Then the slot is free.
  mutating func fire(generation fired: Int) -> Bool {
    guard fired == generation, dueMilliseconds != nil else { return false }
    dueMilliseconds = nil
    return true
  }
}
