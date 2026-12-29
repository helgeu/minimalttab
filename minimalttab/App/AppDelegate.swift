import AppKit
import os

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
  private static let log = Logger(subsystem: "io.github.helgeu.minimalttab", category: "app")
  private var statusItem: NSStatusItem?
  private var monitor: PermissionMonitor?
  private let windowCache = WindowCacheStore()
  #if DEBUG
    private lazy var debugWindows = DebugWindowsMenu { [windowCache] in windowCache.cache.windows }
  #endif
  private let hotkey = HotkeyTap()
  private lazy var switcher = SwitcherController(
    panel: SwitcherPanel(),
    focuser: WindowFocuser { [windowCache] in windowCache.worker(for: $0) },
    windows: { [windowCache] in windowCache.cache.orderedWindows })

  func applicationDidFinishLaunching(_ notification: Notification) {
    hotkey.onEffect = { [switcher] in switcher.run($0) }
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    item.button?.image = NSImage(
      systemSymbolName: "rectangle.on.rectangle", accessibilityDescription: "MinimAltTab")
    statusItem = item
    let monitor = PermissionMonitor { [weak self] state in
      self?.rebuildMenu(state)
      self?.updateHotkey(state)
    }
    self.monitor = monitor
    rebuildMenu(monitor.state)
    updateHotkey(monitor.state)
    Self.log.notice("status item installed")
    monitor.start()
  }

  @objc func openPermissionSettings() {
    monitor?.openSettings()
  }

  private func updateHotkey(_ state: PermissionState) {
    if state == .allowed { hotkey.start() } else { hotkey.stop() }
  }

  private func rebuildMenu(_ state: PermissionState) {
    statusItem?.menu = makeStatusMenu(
      version: AppInfo.versionString(from: Bundle.main.infoDictionary),
      permission: state, target: self, openSettings: #selector(openPermissionSettings))
    #if DEBUG
      if let menu = statusItem?.menu { debugWindows.attach(to: menu) }
    #endif
    if state == .allowed { windowCache.start() }
  }
}
