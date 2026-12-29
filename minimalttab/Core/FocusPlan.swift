enum FocusStep: Equatable, Sendable {
  case unhideApp
  case unminimize
  case raise
  case makeMain
  case activateApp

  /// Steps that need the AX API. The others use `NSRunningApplication`.
  var usesAccessibility: Bool {
    switch self {
    case .unhideApp: return false
    case .unminimize, .raise, .makeMain, .activateApp: return true
    }
  }
}

/// The steps that bring a window to the front, in order.
func focusPlan(for window: WindowInfo) -> [FocusStep] {
  (window.isAppHidden ? [.unhideApp] : [])
    + (window.isMinimized ? [.unminimize] : [])
    + [.raise, .makeMain, .activateApp]
}
