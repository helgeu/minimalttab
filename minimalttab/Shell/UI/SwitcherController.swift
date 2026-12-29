import AppKit

/// Runs the switcher effects: it shows the panel and focuses the chosen window.
/// It reads the cache once per session, so the list does not change while the panel is open.
@MainActor
final class SwitcherController {
  private let panel: SwitcherPanel
  private let focuser: WindowFocusing
  private let windows: () -> [WindowInfo]
  private var snapshot: [WindowInfo] = []

  init(panel: SwitcherPanel, focuser: WindowFocusing, windows: @escaping () -> [WindowInfo]) {
    self.panel = panel
    self.focuser = focuser
    self.windows = windows
  }

  func run(_ effect: SwitcherEffect) {
    switch effect {
    case .show(let step):
      snapshot = windows()
      panel.show(SwitcherList.model(windows: snapshot, step: step))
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
