import Foundation

/// The latest window read of each app. `--dump-windows` uses it to tell an empty
/// list from a failed read.
struct AXReadLedger: Equatable {
  enum State: Equatable {
    case pending
    case succeeded
    case failed(code: Int32, attempt: Int)
  }

  struct Problem: Equatable {
    let pid: Int32
    let appName: String
    let state: State
  }

  private var names: [Int32: String] = [:]
  private var states: [Int32: State] = [:]

  mutating func launched(pid: Int32, name: String) {
    names[pid] = name
    states[pid] = .pending
  }

  mutating func terminated(pid: Int32) {
    names[pid] = nil
    states[pid] = nil
  }

  mutating func readSucceeded(pid: Int32) {
    guard names[pid] != nil else { return }
    states[pid] = .succeeded
  }

  mutating func readFailed(pid: Int32, code: Int32, attempt: Int) {
    guard names[pid] != nil else { return }
    states[pid] = .failed(code: code, attempt: attempt)
  }

  /// Apps whose latest read did not succeed. An app that had a failure and then a
  /// good read is not a problem.
  var problems: [Problem] {
    states.filter { $0.value != .succeeded }
      .map { Problem(pid: $0.key, appName: names[$0.key] ?? "", state: $0.value) }
      .sorted { $0.pid < $1.pid }
  }

  /// One line per problem for stderr. Empty when every read succeeded.
  var report: String {
    problems.map { problem in
      switch problem.state {
      case .pending:
        "ax read failed: \(problem.appName) (pid \(problem.pid)): no read finished\n"
      case .failed(let code, let attempt):
        "ax read failed: \(problem.appName) (pid \(problem.pid)): AXError \(code), attempt \(attempt)\n"
      case .succeeded:
        ""
      }
    }.joined()
  }
}
