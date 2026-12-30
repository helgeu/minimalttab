/// What the worker knows about a window that the last window list no longer holds.
struct KnownWindowProbe: Equatable {
  var id: UInt64
  /// True when the app sent `kAXUIElementDestroyedNotification` for the window.
  var destroyed: Bool
  /// Result code of a cheap read of the window (role). 0 is success.
  var readCode: Int32
}

/// An app may leave a window out of `kAXWindowsAttribute` when the window is on another
/// Space. The window element stays valid. The cache keeps such a window until it is
/// destroyed or its element stops answering.
enum OffSpaceKeep {
  /// Upper bound on kept windows per app.
  static let limit = 64

  /// Ids to keep, in input order, at most `limit`.
  static func kept(_ probes: [KnownWindowProbe]) -> [UInt64] {
    let alive = probes.filter { !$0.destroyed && $0.readCode == 0 }
    return alive.prefix(limit).map(\.id)
  }
}
