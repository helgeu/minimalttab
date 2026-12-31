import Foundation

/// The latest window read of each app. `--dump-windows` uses it to tell an empty
/// list from a failed read.
struct AXReadLedger: Equatable {
  enum State: Equatable {
    case pending
    case succeeded
    case failed(code: Int32, attempt: Int)
    case notRunning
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

  /// Splits the problems by the pids that must read well. `nil` means every app is required.
  /// A required pid that is not running (or ended) blocks too: nothing can be read from it.
  func decide(required: Set<Int32>?) -> Decision {
    guard let required else { return Decision(blocking: problems, ignored: []) }
    var blocking = problems.filter { required.contains($0.pid) }
    for pid in required.sorted() where states[pid] == nil {
      blocking.append(Problem(pid: pid, appName: "", state: .notRunning))
    }
    return Decision(blocking: blocking, ignored: problems.filter { !required.contains($0.pid) })
  }

  struct Decision: Equatable {
    let blocking: [Problem]
    let ignored: [Problem]

    /// Blocking problems are errors. Ignored ones are notes. Empty when every read succeeded.
    var report: String {
      blocking.map { AXReadLedger.line($0, prefix: "ax read failed") }.joined()
        + ignored.map { AXReadLedger.line($0, prefix: "note: ignored ax read failure") }.joined()
    }
  }

  /// One line per problem for stderr. Empty when every read succeeded.
  var report: String { decide(required: nil).report }

  fileprivate static func line(_ problem: Problem, prefix: String) -> String {
    let who = "\(problem.appName) (pid \(problem.pid))"
    switch problem.state {
    case .pending: return "\(prefix): \(who): no read finished\n"
    case .notRunning: return "\(prefix): required pid \(problem.pid) is not running\n"
    case .failed(let code, let attempt):
      return "\(prefix): \(who): AXError \(code), attempt \(attempt)\n"
    case .succeeded: return ""
    }
  }
}
