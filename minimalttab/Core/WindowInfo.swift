struct WindowInfo: Equatable, Sendable, Identifiable {
  /// Per-session id. The shell assigns it. It is stable while the window lives.
  let id: UInt64
  /// Real window number. Nil when the private call in `Shell/Private/` is missing or fails.
  var windowID: UInt32?
  let pid: Int32
  var bundleID: String?
  var appName: String
  var title: String
  var isMinimized: Bool
  var isAppHidden: Bool
  var role: String?
  var subrole: String?
  /// True for a list entry that stands for a running app with no switchable window
  /// (`WindowInfo.appOnly`). It has no window to raise; choosing it reopens the app.
  var isAppOnly = false
}

enum WindowRules {
  static let windowRole = "AXWindow"
  static let standardSubrole = "AXStandardWindow"
  static let dialogSubrole = "AXDialog"

  /// A window is switchable when its role is AXWindow and its subrole is
  /// AXStandardWindow. Some apps give no subrole. We accept those too.
  /// Dialogs, floating windows, and system dialogs are not switchable.
  /// Exception: macOS 27 (seen on 27.0.1 and 27.2.1) reports AXDialog for a
  /// minimized window and for a window of a hidden app. In these two states we
  /// use the subrole that we saw while the window was visible. Without that
  /// history we accept AXDialog.
  static func isSwitchable(_ window: WindowInfo, visibleSubrole: VisibleSubrole? = nil) -> Bool {
    guard window.role == windowRole else { return false }
    switch window.subrole {
    case nil, standardSubrole: return true
    case dialogSubrole:
      guard window.isMinimized || window.isAppHidden else { return false }
      guard let visibleSubrole else { return true }
      return visibleSubrole.subrole == nil || visibleSubrole.subrole == standardSubrole
    default: return false
    }
  }

  static func displayTitle(_ window: WindowInfo) -> String {
    window.title.isEmpty ? window.appName : window.title
  }
}

/// The subrole of a window while it was visible (not minimized, app not hidden).
/// `subrole` is nil when the window had none.
struct VisibleSubrole: Equatable, Sendable {
  let pid: Int32
  let subrole: String?
}
