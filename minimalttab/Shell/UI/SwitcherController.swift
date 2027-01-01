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
  private var maxRows = PanelModel.defaultMaxRows
  private let didShow: (_ listed: Int, _ step: Int, _ visible: Int) -> Void
  private var snapshot: [WindowInfo] = []

  init(
    panel: SwitcherPresenting, focuser: WindowFocusing, windows: @escaping () -> [WindowInfo],
    screen: @escaping () -> NSScreen?,
    didShow: @escaping (_ listed: Int, _ step: Int, _ visible: Int) -> Void = { _, _, _ in }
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
      let target = screen() ?? NSScreen.screens.first
      maxRows = PanelMetrics.maxRows(screenVisibleHeight: target.map { $0.visibleFrame.height })
      let model = SwitcherList.model(windows: snapshot, step: step, maxRows: maxRows)
      panel.show(model, on: target)
      didShow(snapshot.count, step, model.rows.count)
    case .select(let step):
      panel.update(SwitcherList.model(windows: snapshot, step: step, maxRows: maxRows))
    case .commit(let step):
      if let target = SwitcherList.target(in: snapshot, step: step) { focuser.focus(target) }
    case .hide:
      panel.hide()
      snapshot = []
    }
  }
}
