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
