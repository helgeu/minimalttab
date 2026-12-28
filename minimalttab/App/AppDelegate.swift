import AppKit
import os

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
  private static let log = Logger(subsystem: "io.github.helgeu.minimalttab", category: "app")
  private var statusItem: NSStatusItem?
  private var monitor: PermissionMonitor?

  func applicationDidFinishLaunching(_ notification: Notification) {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    item.button?.image = NSImage(
      systemSymbolName: "rectangle.on.rectangle", accessibilityDescription: "minimalttab")
    statusItem = item
    let monitor = PermissionMonitor { [weak self] state in self?.rebuildMenu(state) }
    self.monitor = monitor
    rebuildMenu(monitor.state)
    Self.log.info("status item installed")
    monitor.start()
  }

  @objc func openPermissionSettings() {
    monitor?.openSettings()
  }

  private func rebuildMenu(_ state: PermissionState) {
    statusItem?.menu = makeStatusMenu(
      version: AppInfo.versionString(from: Bundle.main.infoDictionary),
      permission: state, target: self, openSettings: #selector(openPermissionSettings))
  }
}
