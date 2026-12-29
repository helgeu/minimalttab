enum StartupOrder {
  /// Puts the visible windows first, in the given front-to-back order of window
  /// numbers. The windows that the order does not name (minimized, hidden app,
  /// other Space, no window number) follow in their current MRU order.
  static func seeded(
    _ mru: MRUList, windows: [WindowInfo], frontToBack: [UInt32]
  ) -> MRUList {
    var idByNumber: [UInt32: UInt64] = [:]
    for window in windows where !window.isMinimized && !window.isAppHidden {
      if let number = window.windowID, idByNumber[number] == nil { idByNumber[number] = window.id }
    }
    let ranked = frontToBack.compactMap { idByNumber[$0] }
    return MRUList(order: ranked + mru.order)
  }
}
