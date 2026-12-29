struct WindowInfo: Equatable, Sendable, Identifiable {
  /// Per-session id. The shell assigns it. It is stable while the window lives.
  let id: UInt64
  /// Real window number. Nil when `_AXUIElementGetWindow` is missing or fails.
  var windowID: UInt32?
  let pid: Int32
  var bundleID: String?
  var appName: String
  var title: String
  var isMinimized: Bool
  var isAppHidden: Bool
  var role: String?
  var subrole: String?
}

enum WindowRules {
  static let windowRole = "AXWindow"
  static let standardSubrole = "AXStandardWindow"
  static let dialogSubrole = "AXDialog"

  /// A window is switchable when its role is AXWindow and its subrole is
  /// AXStandardWindow. Some apps give no subrole. We accept those too.
  /// Dialogs, floating windows, and system dialogs are not switchable.
  /// Exception: macOS reports AXDialog for a minimized window and for a window
  /// of a hidden app. We accept AXDialog in these two states.
  static func isSwitchable(_ window: WindowInfo) -> Bool {
    guard window.role == windowRole else { return false }
    switch window.subrole {
    case nil, standardSubrole: return true
    case dialogSubrole: return window.isMinimized || window.isAppHidden
    default: return false
    }
  }

  static func displayTitle(_ window: WindowInfo) -> String {
    window.title.isEmpty ? window.appName : window.title
  }
}
