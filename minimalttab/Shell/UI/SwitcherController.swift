import AppKit

@MainActor
protocol SwitcherPresenting {
  func show(_ model: PanelModel, on screen: NSScreen?)
  func update(_ model: PanelModel)
  func hide()
}

extension SwitcherPanel: SwitcherPresenting {}

/// Runs the switcher effects: it shows the panel and focuses the chosen window.
/// It reads the cache once per session, so the list does not change while the panel is open.
@MainActor
final class SwitcherController {
  private let panel: SwitcherPresenting
  private let focuser: WindowFocusing
  private let windows: () -> [WindowInfo]
  private let screen: () -> NSScreen?
  private let didShow: (_ listed: Int, _ step: Int) -> Void
  private var snapshot: [WindowInfo] = []

  init(
    panel: SwitcherPresenting, focuser: WindowFocusing, windows: @escaping () -> [WindowInfo],
    screen: @escaping () -> NSScreen?,
    didShow: @escaping (_ listed: Int, _ step: Int) -> Void = { _, _ in }
  ) {
    self.panel = panel
    self.focuser = focuser
    self.windows = windows
    self.screen = screen
    self.didShow = didShow
  }

  func run(_ effect: SwitcherEffect) {
    switch effect {
    case .show(let step):
      snapshot = windows()
      panel.show(SwitcherList.model(windows: snapshot, step: step), on: screen())
      didShow(snapshot.count, step)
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
