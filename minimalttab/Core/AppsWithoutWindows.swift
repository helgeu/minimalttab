/// The "Show apps without windows" setting: the menu text and the panel list that it changes
/// (mtt-ale.43). The setting is off by default.
enum AppsWithoutWindows {
  static let menuTitle = "Show apps without windows"
}

extension WindowInfo {
  /// The list entry of a running app that has no switchable window. The id has counter 0 in
  /// the low half: an app worker counts windows from 1, so it never gives this id to a window.
  static func appOnly(_ record: AppRecord) -> WindowInfo {
    WindowInfo(
      id: UInt64(record.pid) << 32, windowID: nil, pid: record.pid, bundleID: record.bundleID,
      appName: record.appName, title: "", isMinimized: false, isAppHidden: record.isHidden,
      role: nil, subrole: nil, isAppOnly: true)
  }
}

extension WindowCache {
  /// The panel list: the windows, most recently used first. With `includeAppsWithoutWindows`,
  /// one entry per app that has no window follows them, most recently activated app first.
  /// The cache holds regular apps other than MinimAltTab only, so the same filter applies.
  func panelList(includeAppsWithoutWindows: Bool) -> [WindowInfo] {
    let listed = orderedWindows
    guard includeAppsWithoutWindows else { return listed }
    let withWindow = Set(listed.map(\.pid))
    let rank = Dictionary(
      appOrder.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
    let windowless = apps.values.filter { !withWindow.contains($0.pid) }
      .sorted { lhs, rhs in
        (rank[lhs.pid] ?? Int.max, lhs.pid) < (rank[rhs.pid] ?? Int.max, rhs.pid)
      }
    return listed + windowless.map(WindowInfo.appOnly)
  }
}
