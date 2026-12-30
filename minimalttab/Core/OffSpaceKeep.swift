/// What the worker knows about a window that the last window list no longer holds.
struct KnownWindowProbe: Equatable {
  var id: UInt64
  /// True when the app sent `kAXUIElementDestroyedNotification` for the window.
  var destroyed: Bool
  /// Result code of a cheap read of the window (role). 0 is success.
  var readCode: Int32
  /// Uptime in milliseconds of the first of the current run of transient read failures.
  var failingSinceMilliseconds: Int?
}

/// The decision for one probed window. `failingSinceMilliseconds` is the value to remember.
struct KeepDecision: Equatable {
  var id: UInt64
  var keep: Bool
  var failingSinceMilliseconds: Int?
}

/// An app may leave a window out of `kAXWindowsAttribute` when the window is on another
/// Space. The window element stays valid. The cache keeps such a window until it is
/// destroyed, its element is invalid, or reads fail for too long.
enum OffSpaceKeep {
  /// Upper bound on kept windows per app.
  static let limit = 64
  /// `kAXErrorInvalidUIElement`: the element is gone for good.
  static let invalidElement: Int32 = -25202
  /// A busy app can time out for a while (`-25204`). A window that fails this long is dropped:
  /// a refresh runs on every window event, so 5 minutes of failures means a dead element.
  static let transientGraceMilliseconds = 5 * 60 * 1000

  /// A decision per probe, in input order. At most `limit` windows are kept.
  static func decide(_ probes: [KnownWindowProbe], nowMilliseconds: Int) -> [KeepDecision] {
    var keptCount = 0
    return probes.map { probe in
      let verdict = verdict(of: probe, nowMilliseconds: nowMilliseconds)
      guard verdict.keep, keptCount < limit else {
        return KeepDecision(id: probe.id, keep: false, failingSinceMilliseconds: nil)
      }
      keptCount += 1
      return KeepDecision(
        id: probe.id, keep: true, failingSinceMilliseconds: verdict.failingSince)
    }
  }

  private static func verdict(of probe: KnownWindowProbe, nowMilliseconds: Int) -> (
    keep: Bool, failingSince: Int?
  ) {
    if probe.destroyed || probe.readCode == invalidElement { return (false, nil) }
    if probe.readCode == 0 { return (true, nil) }
    let since = probe.failingSinceMilliseconds ?? nowMilliseconds
    return (nowMilliseconds - since < transientGraceMilliseconds, since)
  }
}
