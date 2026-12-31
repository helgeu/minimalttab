#if DEBUG
  /// A focuser that does nothing. Demo list mode uses it: demo rows are not real windows.
  @MainActor
  struct NoFocus: WindowFocusing {
    func focus(_ window: WindowInfo) {}
  }
#endif
