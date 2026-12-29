#if DEBUG
  import AppKit

  /// Debug builds only. Adds a submenu that lists the cached windows. It
  /// reloads when the app delegate calls `reload()`
  /// as the status menu opens.
  @MainActor
  final class DebugWindowsMenu {
    private let item = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let submenu = NSMenu()
    private let windows: @MainActor () -> [WindowInfo]

    init(windows: @escaping @MainActor () -> [WindowInfo]) {
      self.windows = windows
      item.submenu = submenu
      reload()
    }

    func attach(to menu: NSMenu) {
      guard item.menu !== menu else { return }
      item.menu?.removeItem(item)
      menu.insertItem(item, at: max(menu.items.count - 2, 0))
    }

    func reload() {
      let list = windows().sorted { ($0.appName, $0.id) < ($1.appName, $1.id) }
      item.title = "Debug: Windows (\(list.count))"
      submenu.removeAllItems()
      for window in list {
        var line = "\(window.appName) — \(WindowRules.displayTitle(window))"
        if window.isMinimized { line += " [min]" }
        if window.isAppHidden { line += " [hidden]" }
        let entry = NSMenuItem(title: line, action: nil, keyEquivalent: "")
        entry.isEnabled = false
        submenu.addItem(entry)
      }
    }
  }
#endif
