import Foundation

/// Rules for leaving full screen in the `fullscreen-exit-probe` (mtt-bom.5).
enum FullScreenExit {
  /// Exit order: the window that entered last owns the active Space, so it leaves first.
  static func order(entered: [String]) -> [String] {
    entered.reversed()
  }

  /// Titles that the AX write did not bring out of full screen. Only a read that says `true`
  /// counts: an unreadable state (`nil`) never triggers the toggle, which would re-enter full screen.
  static func needsToggle(entered: [String], stillFullScreen: [String: Bool?]) -> [String] {
    order(entered: entered).filter { (stillFullScreen[$0] ?? nil) == true }
  }
}
