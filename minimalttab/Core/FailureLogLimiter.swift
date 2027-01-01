/// Limits a repeating failure log by key: the first failure of a key logs at once. Later
/// failures of the same key log at most once per `interval` seconds, with the count
/// since the last line. A key that reads well again, or that left the list, starts over.
struct FailureLogLimiter<Key: Hashable & Sendable>: Equatable, Sendable {
  static var interval: Int { 60 }

  private struct State: Equatable, Sendable {
    var lastLogged: Int
    var suppressed: Int
  }
  private var states: [Key: State] = [:]

  /// Returns the keys to log now, each with its count since the last line.
  mutating func due(for keys: [Key], nowSeconds now: Int) -> [(key: Key, count: Int)] {
    let failing = Set(keys)
    states = states.filter { failing.contains($0.key) }
    var lines: [(key: Key, count: Int)] = []
    for key in keys {
      guard var state = states[key] else {
        states[key] = State(lastLogged: now, suppressed: 0)
        lines.append((key, 1))
        continue
      }
      if now - state.lastLogged >= Self.interval {
        lines.append((key, state.suppressed + 1))
        state = State(lastLogged: now, suppressed: 0)
      } else {
        state.suppressed += 1
      }
      states[key] = state
    }
    return lines
  }
}

/// Limits `ax.role.failed` lines per window.
struct RoleLogLimiter: Equatable, Sendable {
  static let interval = FailureLogLimiter<UInt64>.interval

  private var limiter = FailureLogLimiter<UInt64>()

  /// Returns the failures to log now, each with its count since the last line.
  mutating func lines(
    for failures: [RoleFailure], nowSeconds now: Int
  ) -> [(failure: RoleFailure, count: Int)] {
    let byWindow = Dictionary(failures.map { ($0.windowID, $0) }, uniquingKeysWith: { $1 })
    return limiter.due(for: failures.map(\.windowID), nowSeconds: now).compactMap { line in
      byWindow[line.key].map { ($0, line.count) }
    }
  }
}

/// Limits `ax.attr.failed` lines per window and attribute.
struct AttributeLogLimiter: Equatable, Sendable {
  private var limiter = FailureLogLimiter<AttributeKey>()

  private struct AttributeKey: Hashable, Sendable {
    let windowID: UInt64
    let attribute: WindowAttribute
  }

  mutating func lines(
    for failures: [AttributeFailure], nowSeconds now: Int
  ) -> [(failure: AttributeFailure, count: Int)] {
    let keys = failures.map { AttributeKey(windowID: $0.windowID, attribute: $0.attribute) }
    let byKey = Dictionary(zip(keys, failures), uniquingKeysWith: { $1 })
    return limiter.due(for: keys, nowSeconds: now).compactMap { line in
      byKey[line.key].map { ($0, line.count) }
    }
  }
}
