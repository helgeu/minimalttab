import Foundation

/// Reads the `--require-pid <pid>` flags of `--dump-windows`.
enum RequirePidArguments {
  enum Result: Equatable {
    /// No flag: every app is required.
    case allApps
    case pids(Set<Int32>)
    /// A flag has no value or a value that is not a number.
    case invalid(String)
  }

  static func parse(_ arguments: [String]) -> Result {
    var pids = Set<Int32>()
    for (index, argument) in arguments.enumerated() where argument == "--require-pid" {
      guard index + 1 < arguments.count else {
        return .invalid("--require-pid needs a pid value\n")
      }
      let value = arguments[index + 1]
      guard let pid = Int32(value) else {
        return .invalid("--require-pid value is not a number: \(value)\n")
      }
      pids.insert(pid)
    }
    return pids.isEmpty ? .allApps : .pids(pids)
  }
}
