import Foundation

/// Why a GUI e2e run cannot judge the product: the owner or another app used the Mac.
enum Interference: Equatable {
  case focus(frontPid: Int32?)
  case input(foreignKeyDowns: Int)

  /// Text for the INCONCLUSIVE line.
  var reason: String {
    switch self {
    case .focus(let pid):
      return "another app took the keyboard focus (front pid \(pid.map(String.init) ?? "none"))"
    case .input(let count):
      return "\(count) key press(es) that the test did not post"
    }
  }
}

/// Pure decision. `allowedPids` are the processes that the run started (fixtures, the
/// MinimAltTab instance). Focus on any other process is interference. `foreignKeyDowns`
/// is the key-down count that the test did not post itself.
func classifyInterference(
  frontPid: Int32?, allowedPids: Set<Int32>, foreignKeyDowns: Int
) -> Interference? {
  if foreignKeyDowns > 0 { return .input(foreignKeyDowns: foreignKeyDowns) }
  guard let frontPid, allowedPids.contains(frontPid) else { return .focus(frontPid: frontPid) }
  return nil
}
