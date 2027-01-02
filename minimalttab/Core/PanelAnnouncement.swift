import Foundation

/// The text that VoiceOver speaks for the panel (mtt-ale.41). The panel never takes focus, so
/// VoiceOver does not enter it; the shell posts this text as an announcement instead.
enum PanelAnnouncement {
  /// Longest spoken title, in characters.
  static let maxTitleLength = 80

  /// The text to speak, or nil when nothing is new. Opening always speaks. A refresh with the
  /// same selection as `lastSelectedID` stays silent.
  static func text(for model: PanelModel, opening: Bool, lastSelectedID: UInt64?) -> String? {
    guard let selected = model.rows.first(where: \.isSelected) else { return nil }
    if !opening && selected.id == lastSelectedID { return nil }
    let row = describe(selected, position: position(of: selected, in: model), total: model.total)
    guard opening else { return row }
    let count = model.total == 1 ? "1 window" : "\(model.total) windows"
    return "Window switcher, \(count). \(row)"
  }

  private static func position(of row: PanelRow, in model: PanelModel) -> Int {
    model.above + (model.rows.firstIndex(of: row) ?? 0) + 1
  }

  private static func describe(_ row: PanelRow, position: Int, total: Int) -> String {
    if row.isAppOnly { return "\(row.appName), no window" }
    let title = shortened(row.title)
    let place = "\(position) of \(total)"
    // An empty window title shows the app name as the row title: say it once.
    return title == shortened(row.appName)
      ? "\(title), \(place)" : "\(title), \(shortened(row.appName)), \(place)"
  }

  private static func shortened(_ text: String) -> String {
    guard text.count > maxTitleLength else { return text }
    return String(text.prefix(maxTitleLength)).trimmingCharacters(in: .whitespaces)
  }

  /// The label that a row exposes to the accessibility tree.
  static func rowLabel(_ row: PanelRow) -> String {
    if row.isAppOnly { return "\(row.appName), no window" }
    let state = row.isMinimized ? ", minimized" : row.isAppHidden ? ", hidden" : ""
    let title = shortened(row.title)
    let base = title == shortened(row.appName) ? title : "\(title), \(shortened(row.appName))"
    return base + state
  }
}
