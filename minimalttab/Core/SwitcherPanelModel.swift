struct PanelRow: Equatable, Sendable, Identifiable {
  let id: UInt64
  let pid: Int32
  let bundleID: String?
  let title: String
  let isMinimized: Bool
  let isAppHidden: Bool
  let isSelected: Bool
}

/// Where the panel may take a row icon from.
enum PanelIconSource: Equatable, Sendable {
  case runningApp(pid: Int32)
  case bundleID(String)
  case symbol

  /// The sources to try, best first. Pid 0 or below is no process (a demo row, or
  /// the kernel), so it gets no running-app source. The symbol is always last.
  static func sources(pid: Int32, bundleID: String?) -> [PanelIconSource] {
    var result: [PanelIconSource] = []
    if pid > 0 { result.append(.runningApp(pid: pid)) }
    if let bundleID, !bundleID.isEmpty { result.append(.bundleID(bundleID)) }
    result.append(.symbol)
    return result
  }
}

struct PanelModel: Equatable, Sendable {
  static let maxRows = 12

  let rows: [PanelRow]
  /// Windows in the list before the first row and after the last row.
  var above = 0
  var below = 0
  static let empty = PanelModel(rows: [])
}

/// Sizes in points. The shell draws with these; the row cap is computed from them.
enum PanelMetrics {
  static let rowHeight = 36.0
  static let rowSpacing = 2.0
  static let padding = 10.0
  static let indicatorHeight = 20.0
  /// Share of the display's visible height that the panel may use.
  static let heightShare = 0.8

  /// Height of the panel for `rows` rows and the shown indicators.
  static func height(rows: Int, indicators: Int) -> Double {
    Double(rows) * (rowHeight + rowSpacing) + Double(indicators) * (indicatorHeight + rowSpacing)
      + padding * 2
  }

  /// Panel height that is not rows: padding and both indicators.
  static let chrome = height(rows: 0, indicators: 2)

  /// Rows that fit in `heightShare` of the display, at least `PanelModel.maxRows`.
  /// On a display too short for that many rows, the cap drops to the rows that fit the
  /// whole visible height, so the panel frame stays on the screen (never below 1).
  /// Nil height (no screen info) gives `PanelModel.maxRows`.
  static func maxRows(
    screenVisibleHeight: Double?, rowHeight: Double = rowHeight + rowSpacing,
    chrome: Double = chrome
  ) -> Int {
    guard let screenVisibleHeight, rowHeight > 0 else { return PanelModel.maxRows }
    func rows(fitting height: Double) -> Int {
      Int(((height - chrome) / rowHeight).rounded(.down))
    }
    let floor = max(1, min(PanelModel.maxRows, rows(fitting: screenVisibleHeight)))
    return max(rows(fitting: screenVisibleHeight * heightShare), floor)
  }
}

/// System events that can leave the panel open without a commit.
/// Sources (Apple docs, NSWorkspace notifications): `sessionDidResignActiveNotification`
/// (user switch), `screensDidSleepNotification` (display sleep, which the screen
/// lock follows when a lock-on-sleep setting is on) and `willSleepNotification`
/// always close the panel. `sessionDidBecomeActiveNotification` and
/// `screensDidWakeNotification` close it when Option is no longer held: a plain lock
/// (no display sleep) hides the Option release from the key listener.
enum SystemInterruption: CaseIterable, Sendable {
  case sessionResigned
  case screensSleep
  case systemSleep
  case sessionBecameActive
  case screensWake

  /// The event to apply, or nil when the system event changes nothing.
  func event(optionHeld: Bool) -> SwitcherEvent? {
    switch self {
    case .sessionResigned, .screensSleep, .systemSleep: return .reset
    case .sessionBecameActive, .screensWake: return optionHeld ? nil : .reset
    }
  }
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
          id: window.id, pid: window.pid, bundleID: window.bundleID,
          title: WindowRules.displayTitle(window),
          isMinimized: window.isMinimized, isAppHidden: window.isAppHidden,
          isSelected: index == selected)
      },
      above: range.lowerBound, below: windows.count - range.upperBound)
  }
}
