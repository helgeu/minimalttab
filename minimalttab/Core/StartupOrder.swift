enum StartupOrder {
  /// Puts the visible windows first, in the given front-to-back order of window
  /// numbers. A window that the user focused before the seed stays in front of the
  /// seeded order (`focusedBefore`, most recent first). The windows that the order does not
  /// name (minimized, hidden app, other Space, no window number) follow in their current MRU
  /// order.
  static func seeded(
    _ mru: MRUList, windows: [WindowInfo], frontToBack: [UInt32],
    focusedBefore: [UInt64] = []
  ) -> MRUList {
    var idByNumber: [UInt32: UInt64] = [:]
    for window in windows where !window.isMinimized && !window.isAppHidden {
      if let number = window.windowID, idByNumber[number] == nil { idByNumber[number] = window.id }
    }
    let ranked = frontToBack.compactMap { idByNumber[$0] }
    let live = Set(windows.map(\.id))
    let pinned = focusedBefore.filter(live.contains)
    return MRUList(order: pinned + ranked + mru.order)
  }
}
