enum FocusStep: Equatable, Sendable {
  case unhideApp
  case unminimize
  case raise
  case makeMain
  case activateApp
  /// Sends the reopen event that a Dock click sends, so the app can open a window.
  case reopenApp

  /// Steps that need the AX API. The others use `NSRunningApplication`.
  var usesAccessibility: Bool {
    switch self {
    case .unhideApp, .reopenApp: return false
    case .unminimize, .raise, .makeMain, .activateApp: return true
    }
  }
}

/// The steps that bring a window to the front, in order.
func focusPlan(for window: WindowInfo) -> [FocusStep] {
  if window.isAppOnly { return (window.isAppHidden ? [.unhideApp] : []) + [.reopenApp] }
  return (window.isAppHidden ? [.unhideApp] : [])
    + (window.isMinimized ? [.unminimize] : [])
    + [.raise, .makeMain, .activateApp]
}
