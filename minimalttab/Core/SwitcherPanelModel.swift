struct PanelRow: Equatable, Sendable, Identifiable {
  let id: UInt64
  let pid: Int32
  let title: String
  let isMinimized: Bool
  let isAppHidden: Bool
  let isSelected: Bool
}

struct PanelModel: Equatable, Sendable {
  static let maxRows = 12

  let rows: [PanelRow]
  static let empty = PanelModel(rows: [])
}

enum SwitcherList {
  /// The window that a commit at `step` focuses. Nil when the list is empty.
  static func target(in windows: [WindowInfo], step: Int) -> WindowInfo? {
    Hotkey.index(forStep: step, count: windows.count).map { windows[$0] }
  }

  /// At most `maxRows` rows, kept around the selection.
  static func visibleRange(count: Int, selected: Int, maxRows: Int) -> Range<Int> {
    guard count > maxRows else { return 0..<max(count, 0) }
    let start = min(max(selected - maxRows / 2, 0), count - maxRows)
    return start..<(start + maxRows)
  }

  static func model(
    windows: [WindowInfo], step: Int, maxRows: Int = PanelModel.maxRows
  ) -> PanelModel {
    guard let selected = Hotkey.index(forStep: step, count: windows.count) else { return .empty }
    let range = visibleRange(count: windows.count, selected: selected, maxRows: maxRows)
    return PanelModel(
      rows: range.map { index in
        let window = windows[index]
        return PanelRow(
          id: window.id, pid: window.pid, title: WindowRules.displayTitle(window),
          isMinimized: window.isMinimized, isAppHidden: window.isAppHidden,
          isSelected: index == selected)
      })
  }
}
