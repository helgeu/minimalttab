/// A window with no role is not switchable, so a failed role read drops the window
/// from the cache. A busy app can fail one read (-25204) although the window is fine.
/// The worker keeps the last good role of each window and holds back a new window
/// with no known role, so a busy app never costs the cache a window (mtt-zp3.77).
struct WindowRoleRead: Equatable, Sendable {
  var info: WindowInfo
  /// `AXError.rawValue` of the role read; 0 is success.
  var roleCode: Int32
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
  /// Every transient role failure of this read, for the logs.
  var failures: [RoleFailure]

  /// True when the worker must read the list again to get a role for a held-back window.
  var needsRetry: Bool { !heldBack.isEmpty }
}

enum WindowReadRetry {
  static func isTransient(code: Int32) -> Bool {
    SubscriptionRetry.retryable.contains(code)
  }

  /// Pure. A good read replaces the role. A transient failure keeps the old role, or
  /// holds the window back when it has none. Another error is final: the window goes
  /// on as read. A window that left the list is not in `roles` any more.
  static func resolve(reads: [WindowRoleRead], lastKnown: [UInt64: String]) -> RoleResolution {
    var result = RoleResolution(windows: [], heldBack: [], roles: [:], failures: [])
    for read in reads {
      var info = read.info
      let id = info.id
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
}

/// Counts retry rounds of one delayed refresh chain. `limit` nil: no limit, and the
/// delay stays capped by `RefreshBackoff`.
struct RetryRounds: Equatable, Sendable {
  let limit: Int?
  private(set) var rounds = 0

  init(limit: Int?) {
    self.limit = limit
  }

  /// The number of the next round, or nil when the budget is used up.
  mutating func next() -> Int? {
    if let limit, rounds >= limit { return nil }
    rounds += 1
    return rounds
  }

  /// Call after a success, and when new work needs a fresh budget.
  mutating func reset() {
    rounds = 0
  }
}
