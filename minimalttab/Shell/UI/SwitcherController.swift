import AppKit

/// Runs the switcher effects: it shows the panel and focuses the chosen window.
/// It reads the cache once per session, so the list does not change while the panel is open.
@MainActor
final class SwitcherController {
  private let panel: SwitcherPanel
  private let focuser: WindowFocusing
  private let windows: () -> [WindowInfo]
  private let screen: () -> NSScreen?
  private var snapshot: [WindowInfo] = []

  init(
    panel: SwitcherPanel, focuser: WindowFocusing, windows: @escaping () -> [WindowInfo],
    screen: @escaping () -> NSScreen?
  ) {
    self.panel = panel
    self.focuser = focuser
    self.windows = windows
    self.screen = screen
  }

  func run(_ effect: SwitcherEffect) {
    switch effect {
    case .show(let step):
      snapshot = windows()
      panel.show(SwitcherList.model(windows: snapshot, step: step), on: screen())
    case .select(let step):
      panel.update(SwitcherList.model(windows: snapshot, step: step))
    case .commit(let step):
      if let target = SwitcherList.target(in: snapshot, step: step) { focuser.focus(target) }
    case .hide:
      panel.hide()
      snapshot = []
    }
  }
}
