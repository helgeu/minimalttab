/// Decides when the status menu may be replaced. A menu that is open must stay the same
/// object, so a rebuild that is asked for while it is open waits until it closes.
struct MenuRebuildGate: Equatable, Sendable {
  private(set) var isOpen = false
  private(set) var isPending = false

  /// A rebuild is wanted. Returns true when the caller may rebuild now.
  mutating func request() -> Bool {
    guard isOpen else { return true }
    isPending = true
    return false
  }

  mutating func didOpen() {
    isOpen = true
  }

  /// The menu closed. Returns true when a rebuild that was asked for meanwhile must run now.
  mutating func didClose() -> Bool {
    isOpen = false
    defer { isPending = false }
    return isPending
  }
}
