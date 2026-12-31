/// A window with no role is not switchable, so a failed role read drops the window
/// from the cache. A busy app can fail one read (-25204) although the window is fine.
/// The worker keeps the last good role of each window and holds back a new window
/// with no known role, so a busy app never costs the cache a window (mtt-zp3.77).
struct WindowRoleRead: Equatable, Sendable {
  var info: WindowInfo
  /// `AXError.rawValue` of the role read; 0 is success.
  var roleCode: Int32
  /// `AXError.rawValue` of the title, minimized and subrole reads; 0 is success.
  var titleCode: Int32 = 0
  var minimizedCode: Int32 = 0
  var subroleCode: Int32 = 0
}

/// The last good title, minimized and subrole values of one window (mtt-zp3.140).
struct KeptAttributes: Equatable, Sendable {
  var title: String
  var isMinimized: Bool
  var subrole: String?
}

struct RoleFailure: Equatable, Sendable {
  let windowID: UInt64
  let code: Int32
}

struct RoleResolution: Equatable, Sendable {
  /// Windows to deliver. A window with a failed role read carries its last good role.
  var windows: [WindowInfo]
  /// New windows with a failed role read and no known role. They are not delivered.
  var heldBack: [UInt64]
  /// Last good role of each window that is still in the list.
  var roles: [UInt64: String]
  /// Last good title, minimized and subrole values of each window that is still in the list.
  var attributes: [UInt64: KeptAttributes] = [:]
  /// Every transient role failure of this read, for the logs.
  var failures: [RoleFailure]

  /// Windows whose title, minimized or subrole read failed with a transient error.
  var attributeFailed: [UInt64] = []

  /// True when the worker must read the list again: a held-back window needs a role,
  /// or a window shows a kept title, minimized or subrole value that may be stale.
  var needsRetry: Bool { !heldBack.isEmpty || !attributeFailed.isEmpty }
}

enum WindowReadRetry {
  static func isTransient(code: Int32) -> Bool {
    SubscriptionRetry.retryable.contains(code)
  }

  /// Pure. A good read replaces the role. A transient failure keeps the old role, or
  /// holds the window back when it has none. Another error is final: the window goes
  /// on as read. A window that left the list is not in `roles` any more.
  static func resolve(
    reads: [WindowRoleRead], lastKnown: [UInt64: String],
    lastAttributes: [UInt64: KeptAttributes] = [:]
  ) -> RoleResolution {
    var result = RoleResolution(windows: [], heldBack: [], roles: [:], failures: [])
    for read in reads {
      var info = read.info
      let id = info.id
      if hasTransientAttributeFailure(read) { result.attributeFailed.append(id) }
      keepAttributes(&info, read, last: lastAttributes[id])
      result.attributes[id] = KeptAttributes(
        title: info.title, isMinimized: info.isMinimized, subrole: info.subrole)
      guard isTransient(code: read.roleCode) else {
        if let role = info.role { result.roles[id] = role }
        result.windows.append(info)
        continue
      }
      result.failures.append(RoleFailure(windowID: id, code: read.roleCode))
      guard let role = lastKnown[id] else {
        result.heldBack.append(id)
        continue
      }
      info.role = role
      result.roles[id] = role
      result.windows.append(info)
    }
    return result
  }

  private static func hasTransientAttributeFailure(_ read: WindowRoleRead) -> Bool {
    isTransient(code: read.titleCode) || isTransient(code: read.minimizedCode)
      || isTransient(code: read.subroleCode)
  }

  /// A transient failure of the title, minimized or subrole read keeps the last good
  /// value. A window with no known value shows the value that was read.
  private static func keepAttributes(
    _ info: inout WindowInfo, _ read: WindowRoleRead, last: KeptAttributes?
  ) {
    guard let last else { return }
    if isTransient(code: read.titleCode) { info.title = last.title }
    if isTransient(code: read.minimizedCode) { info.isMinimized = last.isMinimized }
    if isTransient(code: read.subroleCode) { info.subrole = last.subrole }
  }
}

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

/// Limits `ax.role.failed` lines: the first failure of a window logs at once. Later
/// failures of the same window log at most once per `interval` seconds, with the count
/// since the last line. A window that reads well again, or that left the list, starts over.
struct RoleLogLimiter: Equatable, Sendable {
  static let interval = 60

  private struct State: Equatable, Sendable {
    var lastLogged: Int
    var suppressed: Int
  }
  private var states: [UInt64: State] = [:]

  /// Returns the failures to log now, each with its count since the last line.
  mutating func lines(
    for failures: [RoleFailure], nowSeconds now: Int
  ) -> [(failure: RoleFailure, count: Int)] {
    let failing = Set(failures.map(\.windowID))
    states = states.filter { failing.contains($0.key) }
    var lines: [(failure: RoleFailure, count: Int)] = []
    for failure in failures {
      guard var state = states[failure.windowID] else {
        states[failure.windowID] = State(lastLogged: now, suppressed: 0)
        lines.append((failure, 1))
        continue
      }
      if now - state.lastLogged >= Self.interval {
        lines.append((failure, state.suppressed + 1))
        state = State(lastLogged: now, suppressed: 0)
      } else {
        state.suppressed += 1
      }
      states[failure.windowID] = state
    }
    return lines
  }
}
