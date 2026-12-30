import AppKit
import os

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
  private static let log = Logger(subsystem: "io.github.helgeu.minimalttab", category: "app")
  private var statusItem: NSStatusItem?
  private var monitor: PermissionMonitor?
  private let sink = TelemetrySink.os
  private lazy var windowCache = WindowCacheStore(
    observer: WindowCacheObserver.silent.observed(by: sink))
  #if DEBUG
    private lazy var debugWindows = DebugWindowsMenu { [windowCache] in windowCache.cache.windows }
  #endif
  private let hotkey = HotkeyTap()
  private let loginItem: LoginItemService = MainAppLoginItem()
  private var permission: PermissionState = .notAllowed
  private lazy var switcher = SwitcherController(
    panel: SwitcherPanel(),
    focuser: WindowFocuser { [windowCache] in windowCache.worker(for: $0) },
    windows: { [windowCache] in windowCache.cache.orderedWindows },
    screen: { [weak self] in self?.panelScreen() },
    didShow: PanelObserver.observed(
      by: sink, cache: { [windowCache] in windowCache.cache },
      runningRegular: {
        NSWorkspace.shared.runningApplications
          .filter { $0.activationPolicy == .regular && $0.processIdentifier != getpid() }
          .map(\.processIdentifier)
      }))
  private let displaySetting = PanelDisplaySetting(defaults: .standard)

  func applicationDidFinishLaunching(_ notification: Notification) {
    hotkey.onEffect = { [switcher] in switcher.run($0) }
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    item.button?.image = NSImage(
      systemSymbolName: "rectangle.on.rectangle", accessibilityDescription: "MinimAltTab")
    statusItem = item
    NotificationCenter.default.addObserver(
      forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated { self?.rebuildMenu(self?.permission ?? .notAllowed) }
    }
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

  @objc func showAbout() {
    AboutPanel.show()
  }

  @objc func openPermissionSettings() {
    monitor?.openSettings()
  }

  @objc func toggleLaunchAtLogin() {
    if let message = performLoginItemToggle(loginItem) {
      let alert = NSAlert()
      alert.messageText = "Launch at login"
      alert.informativeText = message
      alert.runModal()
    }
    rebuildMenu(permission)
  }

  @objc func chooseDisplay(_ sender: NSMenuItem) {
    let choice = DisplayChoice(stored: sender.representedObject as? String)
    let name = DisplayProvider.connected.first { .display($0.id) == choice }?.name
    displaySetting.set(choice, name: name ?? displaySetting.lastName)
    rebuildMenu(permission)
  }

  private func panelScreen() -> NSScreen? {
    let displays = DisplayProvider.connected
    let target = PanelDisplay.target(
      choice: displaySetting.choice, connected: displays.map(\.id),
      main: DisplayProvider.mainID,
      focused: DisplayProvider.displayID(at: windowCache.focusedWindowCenter),
      mouse: DisplayProvider.mouseID)
    return target.flatMap(DisplayProvider.screen(for:))
  }

  func menuWillOpen(_ menu: NSMenu) {
    applyLoginStatus(loginItem.status, to: menu)
    #if DEBUG
      debugWindows.reload()
    #endif
  }

  private func updateHotkey(_ state: PermissionState) {
    if state == .allowed { hotkey.start() } else { hotkey.stop() }
  }

  private func rebuildMenu(_ state: PermissionState) {
    permission = state
    statusItem?.menu = makeStatusMenu(
      version: AppInfo.versionString(from: Bundle.main.infoDictionary),
      permission: state, loginStatus: loginItem.status,
      displayEntries: PanelDisplay.menuEntries(
        choice: displaySetting.choice, lastName: displaySetting.lastName,
        displays: DisplayProvider.connected),
      target: self,
      showAbout: #selector(showAbout),
      openSettings: #selector(openPermissionSettings),
      toggleLogin: #selector(toggleLaunchAtLogin),
      chooseDisplay: #selector(chooseDisplay(_:)))
    statusItem?.menu?.delegate = self
    #if DEBUG
      if let menu = statusItem?.menu { debugWindows.attach(to: menu) }
    #endif
    if state == .allowed { windowCache.start() }
  }
}
