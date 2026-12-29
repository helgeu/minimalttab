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
  private let loginItem: LoginItemService = MainAppLoginItem()
  private var permission: PermissionState = .notAllowed

  func applicationDidFinishLaunching(_ notification: Notification) {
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

  @objc func toggleLaunchAtLogin() {
    performLoginItemToggle(loginItem)
    rebuildMenu(permission)
  }

  private func updateHotkey(_ state: PermissionState) {
    if state == .allowed { hotkey.start() } else { hotkey.stop() }
  }

  private func rebuildMenu(_ state: PermissionState) {
    permission = state
    statusItem?.menu = makeStatusMenu(
      version: AppInfo.versionString(from: Bundle.main.infoDictionary),
      permission: state, loginStatus: loginItem.status, target: self,
      openSettings: #selector(openPermissionSettings),
      toggleLogin: #selector(toggleLaunchAtLogin))
    #if DEBUG
      if let menu = statusItem?.menu { debugWindows.attach(to: menu) }
    #endif
    if state == .allowed { windowCache.start() }
  }
}
